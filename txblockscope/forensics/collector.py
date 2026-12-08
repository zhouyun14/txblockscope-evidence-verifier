"""Collect an ordered Ethereum mainnet census using public eth_getLogs RPCs."""

from __future__ import annotations

import argparse
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor, as_completed
from dataclasses import dataclass
import json
import logging
from pathlib import Path
import threading
import time
from typing import Any, Dict


DATA_DIR = Path(__file__).resolve().parent / "data"
DATASET_NAME = "mainnet_freeze_dataset.json"
SUMMARY_NAME = "forensics_summary.json"
MANIFEST_NAME = "sha256_manifest.json"
HEAD_BLOCK = 26_540_000
FREEZE_CUTOFF_BLOCK = 26_490_000
FOLLOWUP_BLOCKS = 50_000
LOOKBACK_BLOCKS = 20
TARGETS_PER_QUERY = 40
RETRY_DELAYS = (0.6, 1.2, 2.4, 4.0)
DECIMALS = 6
ZERO_ADDR = "0x" + "0" * 40
TRANSFER_TOPIC = "0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef"
HEAD_END = (HEAD_BLOCK, 999999, 999999)
CLASSIC_CASE = {
    "token": "USDC",
    "target": "0xb3ddec0ccc5c3ba733fcdf5a15f98c95ec5a5fdb",
    "freeze_block": 26_302_175,
    "freeze_block_hex": "0x19156df",
    "freeze_tx_hash": "0x3219fca595a7c0d5c7bb8c246ad364ebeaaed1535aaf5b41c2c1251ef20d30ff",
    "freeze_tx_index": 188,
    "transfer_tx_hash": "0xaa94c85a8c60de9bbe6d22fe1e9699e294da8916f2be40e71a4b958094d4f3e6",
    "transfer_tx_index": 1,
    "amount_raw": 33_005_117_139,
}
TRANSFER_WINDOWS = (
    "pre_20_block_out", "same_block_out", "same_block_pre_in", "pre_20_block_in",
    "post_freeze_50k_in", "post_freeze_in",
)
RPC_ENDPOINTS = (
    ("https://rpc.mevblocker.io", 10_000),
    ("https://rpc.flashbots.net", 2_000),
    ("https://1rpc.io/eth", 1_000),
    ("https://eth.drpc.org", 100),
)
LOG = logging.getLogger(__name__)


@dataclass(frozen=True)
class EventABI:
    name: str
    kind: str
    topic: str


@dataclass(frozen=True)
class Token:
    symbol: str
    token_id: str
    address: str
    paradigm: str
    windows: tuple[tuple[int, int], ...]
    minimum: int
    events: tuple[EventABI, ...]


TOKENS = (
    Token("USDT", "ethereum-usdt", "0xdac17f958d2ee523a2206206994597c13d831ec7",
          "unidirectional_blacklist", ((25_080_000, 25_240_000), (26_260_000, FREEZE_CUTOFF_BLOCK)), 65, (
              EventABI("AddedBlackList", "freeze", "0x42e160154868087d6bfdc0ca23d96a1c1cfa32f1b72ba9ba27b69b98a0d819dc"),
              EventABI("RemovedBlackList", "unfreeze", "0xd7e9ec6e6ecd65492dce6bf513cd6867560d49544421d0783ddf06e76c24470c"),
              EventABI("DestroyedBlackFunds", "destroy", "0x61e6e66b0d6339b2980aecc6ccc0039736791f0ccde9ed512e789a7fbdd698c6"),
          )),
    Token("USDC", "circle-usdc-v2", "0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48",
          "bidirectional_blacklist", ((26_260_000, FREEZE_CUTOFF_BLOCK),), 52, (
              EventABI("Blacklisted", "freeze", "0xffa4e6181777692565cf28528fc88fd1516ea86b56da075235fa575af6a4b855"),
              EventABI("UnBlacklisted", "unfreeze", "0x117e3210bb9aa7d9baff172026820255c6f6c30ba8999d1c2fd88e2848137c4e"),
          )),
    Token("PYUSD", "paypal-pyusd", "0x6c3ea9036406852006290770bedfcaba0e23a0e8",
          "bidirectional_blacklist_wipe", ((24_295_000, 24_305_000), (25_800_000, FREEZE_CUTOFF_BLOCK)), 15, (
              EventABI("FreezeAddress", "freeze", "0x1aa660498c83ea285bc55e4cfc00afcaa7120798db87b74f3c0d7c6e001bc392"),
              EventABI("AddressFrozen", "freeze", "0x90811a8edd3b3c17eeaefffc17f639cc69145d41a359c9843994dc2538203690"),
              EventABI("UnfreezeAddress", "unfreeze", "0x150465b020dfc06a59269da94ed66db9b65a516cf4fdd5f583b0f12752339bbe"),
              EventABI("AddressUnfrozen", "unfreeze", "0xc3776b472ebf54114339eec9e4dc924e7ce307a97f5c1ee72b6d474e6e5e8b7c"),
              EventABI("FrozenAddressWiped", "destroy", "0xfc5960f1c5a5d2b60f031bf534af053b1bf7d9881989afaeb8b1d164db23aede"),
          )),
)


class RPCError(RuntimeError):
    pass


class RPCNetworkError(RPCError):
    pass


class LogReadTimeout(RPCNetworkError):
    pass


class LogLimitError(RPCError):
    pass


class MainnetRPC:
    def __init__(self) -> None:
        # Offline analysis does not require requests or a network session.
        import requests

        self.requests = requests
        self.local = threading.local()
        self.lock = threading.Lock()
        self.transports: dict[str, bool | RPCError] = {}
        self.sources: set[str] = set()

    def _request(self, url: str, trust_env: bool, method: str, params: list) -> Any:
        sessions = getattr(self.local, "sessions", None)
        if sessions is None:
            sessions = self.local.sessions = {}
        if trust_env not in sessions:
            sessions[trust_env] = self.requests.Session()
            sessions[trust_env].trust_env = trust_env
        session = sessions[trust_env]
        try:
            response = session.post(url, json={"jsonrpc": "2.0", "id": 1, "method": method,
                                              "params": params}, timeout=20)
        except self.requests.exceptions.ReadTimeout as exc:
            raise LogReadTimeout(f"{url}: {exc}") from exc
        except self.requests.RequestException as exc:
            raise RPCNetworkError(f"{url}: {exc}") from exc
        if response.status_code in (408, 429) or response.status_code >= 500:
            raise RPCNetworkError(f"{url}: HTTP {response.status_code}")
        try:
            body = response.json()
        except ValueError as exc:
            raise RPCNetworkError(f"{url}: invalid JSON (HTTP {response.status_code})") from exc
        if not isinstance(body, dict) or body.get("id") != 1:
            raise RPCError(f"{url}: invalid JSON-RPC response ID for {method}")
        if "error" in body:
            message = str(body["error"]).lower()
            if "rate limit" in message or "too many requests" in message:
                raise RPCNetworkError(f"{url}: {body['error']}")
            if method == "eth_getLogs" and any(word in message for word in (
                "limit", "range", "more than", "too many", "too large", "response size",
            )):
                raise LogLimitError(f"{url}: {body['error']}")
            raise RPCError(f"{url}: {body['error']}")
        if not response.ok or "result" not in body:
            raise RPCError(f"{url}: missing {method} result (HTTP {response.status_code})")
        return body["result"]

    def _retry(self, url: str, trust_env: bool, method: str, params: list,
               retries: int = 4) -> Any:
        for attempt in range(retries + 1):
            try:
                return self._request(url, trust_env, method, params)
            except RPCNetworkError as exc:
                if isinstance(exc, LogReadTimeout) and method == "eth_getLogs":
                    # Re-plan slow log queries instead of repeating a 20-second read.
                    raise
                if attempt == retries:
                    raise
                time.sleep(RETRY_DELAYS[attempt])

    def transport(self, url: str) -> bool:
        with self.lock:
            if url not in self.transports:
                try:
                    self.transports[url] = self._connect(url)
                except RPCError as exc:
                    self.transports[url] = exc
            transport = self.transports[url]
        if isinstance(transport, RPCError):
            raise RPCNetworkError(str(transport)) from transport
        return transport

    def _check_chain(self, url: str, trust_env: bool, retries: int = 4) -> None:
        chain_id = self._retry(url, trust_env, "eth_chainId", [], retries)
        height = self._retry(url, trust_env, "eth_blockNumber", [], retries)
        try:
            chain_id, height = int(chain_id, 16), int(height, 16)
        except (ValueError, TypeError) as exc:
            raise RPCError(f"{url}: invalid chain ID or head height") from exc
        if chain_id != 1 or height < HEAD_BLOCK:
            raise RPCError(f"{url}: chain ID {chain_id}, head {height}, need mainnet through {HEAD_BLOCK}")

    def _connect(self, url: str) -> bool:
        try:
            self._check_chain(url, False, retries=1)
            return False
        except RPCNetworkError:
            if not self.requests.utils.get_environ_proxies(url).get("https"):
                raise
            self._check_chain(url, True)
            LOG.info("Using environment HTTPS proxy for %s after repeated direct failures", url)
            return True

    def call(self, url: str, method: str, params: list) -> Any:
        transport = self.transport(url)
        try:
            return self._retry(url, transport, method, params)
        except LogReadTimeout:
            raise
        except RPCNetworkError:
            if transport or not self.requests.utils.get_environ_proxies(url).get("https"):
                raise
            with self.lock:
                if self.transports[url] is False:
                    self._check_chain(url, True)
                    self.transports[url] = True
                    LOG.info("Switched %s to environment HTTPS proxy", url)
            return self._retry(url, True, method, params)

    def logs(self, query: dict, start: int, end: int, endpoint: int = 0) -> list[dict]:
        url, span = RPC_ENDPOINTS[endpoint]
        block_count = end - start + 1
        if endpoint == len(RPC_ENDPOINTS) - 1 and block_count > 500:
            raise RPCError(f"{url}: fallback is limited to ranges of at most 500 blocks")
        if block_count > span:
            return [log for lo, hi in _ranges(start, end, span)
                    for log in self.logs(query, lo, hi, endpoint)]
        try:
            result = self.call(url, "eth_getLogs", [{**query, "fromBlock": hex(start), "toBlock": hex(end)}])
            if not isinstance(result, list):
                raise RPCError(f"{url}: eth_getLogs did not return a list")
            for log in result:
                if not _matches_filter(log, query, start, end):
                    raise RPCError(f"{url}: eth_getLogs included a removed or out-of-filter log")
            with self.lock:
                self.sources.add(url)
            return result
        except RPCNetworkError as exc:
            error = str(exc)
        except RPCError as exc:
            error = str(exc)
            if start < end:
                mid = (start + end) // 2
                return self.logs(query, start, mid, endpoint) + self.logs(query, mid + 1, end, endpoint)
        next_endpoint = endpoint + 1
        if next_endpoint < len(RPC_ENDPOINTS):
            next_span = RPC_ENDPOINTS[next_endpoint][1]
            if endpoint == 0 and block_count > next_span:
                LOG.debug("Retrying network failure as smaller primary ranges: %d–%d", start, end)
                return [log for lo, hi in _ranges(start, end, next_span)
                        for log in self.logs(query, lo, hi)]
            if next_endpoint < len(RPC_ENDPOINTS) - 1 or block_count <= 500:
                return self.logs(query, start, end, next_endpoint)
            return [log for lo, hi in _ranges(start, end, 500)
                    for log in self.logs(query, lo, hi)]
        raise RPCError(f"Cannot complete eth_getLogs for blocks {start}–{end}, filter {query}: {error}")

    def check_available(self) -> None:
        errors = []
        for url, _ in RPC_ENDPOINTS:
            try:
                self.transport(url)
                return
            except RPCError as exc:
                errors.append(str(exc))
        raise RPCError("No public RPC can serve the fixed mainnet head: " + " | ".join(errors))

    def timestamp(self, block: int, block_hash: str) -> int:
        errors = []
        for url, _ in RPC_ENDPOINTS:
            try:
                result = self.call(url, "eth_getBlockByNumber", [hex(block), False])
                if not result or result.get("hash", "").lower() != block_hash:
                    raise RPCError(f"{url}: unexpected block hash at {block}")
                return int(result["timestamp"], 16)
            except (RPCError, KeyError, TypeError, ValueError) as exc:
                errors.append(str(exc))
        raise RPCError(f"Cannot obtain timestamp for block {block}: " + " | ".join(errors))


def _ranges(start: int, end: int, span: int):
    for lo in range(start, end + 1, span):
        yield lo, min(lo + span - 1, end)


def _matches_filter(log: dict, query: dict, start: int, end: int) -> bool:
    try:
        block = int(log["blockNumber"], 16)
        address = log["address"].lower()
        if log["removed"] or not start <= block <= end or address not in query["address"]:
            return False
        for idx, topic in enumerate(query["topics"]):
            if topic is None:
                continue
            allowed = topic if isinstance(topic, list) else [topic]
            if log["topics"][idx].lower() not in allowed:
                return False
        return True
    except (KeyError, IndexError, AttributeError, TypeError, ValueError):
        return False


def _jobs(start: int, end: int, query: dict):
    for lo, hi in _ranges(start, end, RPC_ENDPOINTS[0][1]):
        yield query, lo, hi


def _fetch(pool: ThreadPoolExecutor, rpc: MainnetRPC, jobs, label: str):
    futures = [pool.submit(rpc.logs, *job) for job in jobs]
    try:
        for count, future in enumerate(as_completed(futures), start=1):
            yield from future.result()
            if count % 30 == 0 or count == len(futures):
                LOG.info("%s: %d/%d RPC ranges complete", label, count, len(futures))
    finally:
        for future in futures:
            future.cancel()


def _address_word(word: str) -> str:
    if len(word) != 64 or word[:24] != "0" * 24:
        raise ValueError(f"Invalid ABI address word: {word}")
    int(word, 16)
    return "0x" + word[-40:]


def position(log: dict) -> tuple[int, int, int]:
    return log["block_number"], log["tx_index"], log["log_index"]


class Evidence:
    def __init__(self, rpc: MainnetRPC) -> None:
        self.rpc = rpc
        self.blocks: dict[int, tuple[str, int]] = {}

    def log(self, raw: dict) -> dict:
        block = int(raw["blockNumber"], 16)
        block_hash = raw["blockHash"].lower()
        timestamp = raw.get("blockTimestamp")
        if timestamp is not None:
            stamp = int(timestamp, 16)
        elif block in self.blocks:
            stamp = self.blocks[block][1]
        else:
            stamp = self.rpc.timestamp(block, block_hash)
        if self.blocks.setdefault(block, (block_hash, stamp)) != (block_hash, stamp):
            raise RPCError(f"Conflicting chain evidence for block {block}")
        return {
            "block_number": block,
            "block_hash": block_hash,
            "block_timestamp": stamp,
            "tx_hash": raw["transactionHash"].lower(),
            "tx_index": int(raw["transactionIndex"], 16),
            "log_index": int(raw["logIndex"], 16),
            "contract_address": raw["address"].lower(),
            "topics": [topic.lower() for topic in raw["topics"]],
            "data": raw["data"].lower(),
        }


def decode_lifecycle(token: Token, log: dict) -> dict:
    topic, *indexed = log["topics"]
    abi = next(abi for abi in token.events if abi.topic == topic)
    data = log["data"][2:]
    if token.symbol == "USDT" and abi.kind == "destroy":
        if indexed or len(data) != 128:
            raise ValueError("Invalid DestroyedBlackFunds log ABI")
        return {**log, "event": abi.name, "kind": abi.kind, "target": _address_word(data[:64]),
                "amount_raw": int(data[64:], 16)}
    if token.symbol == "USDT" and not indexed:
        target = _address_word(data)
    else:
        if len(indexed) != 1 or data:
            raise ValueError(f"Invalid {abi.name} log ABI")
        target = _address_word(indexed[0][2:])
    return {**log, "event": abi.name, "kind": abi.kind, "target": target}


def decode_transfer(log: dict) -> dict:
    topic, sender, recipient = log["topics"]
    if topic != TRANSFER_TOPIC or len(log["data"]) != 66:
        raise ValueError("Invalid Transfer log ABI")
    return {**log, "from": _address_word(sender[2:]), "to": _address_word(recipient[2:]),
            "amount_raw": int(log["data"][2:], 16)}


def _unique(logs) -> list[dict]:
    seen: dict[tuple[int, int], dict] = {}
    for log in logs:
        key = log["block_number"], log["log_index"]
        if seen.setdefault(key, log) != log:
            raise RPCError(f"Conflicting log evidence at block/log index {key}")
    return sorted(seen.values(), key=position)


def _cohort(token: Token, history: list[dict]) -> list[dict]:
    return [log for log in history if log["kind"] == "freeze"
            and any(lo <= log["block_number"] <= hi for lo, hi in token.windows)]


def _census(pool: ThreadPoolExecutor, evidence: Evidence) -> dict:
    histories = {token.symbol: [] for token in TOKENS}
    by_address = {token.address: token for token in TOKENS}
    jobs = []
    starts = sorted({token.windows[0][0] for token in TOKENS})
    for start, stop in zip(starts, starts[1:] + [HEAD_BLOCK + 1]):
        tokens = [token for token in TOKENS if token.windows[0][0] <= start]
        query = {"address": [token.address for token in tokens],
                 "topics": [[abi.topic for token in tokens for abi in token.events]]}
        jobs.extend(_jobs(start, stop - 1, query))
    for raw in _fetch(pool, evidence.rpc, jobs, "Freeze lifecycle census"):
        token = by_address[raw["address"].lower()]
        histories[token.symbol].append(decode_lifecycle(token, evidence.log(raw)))
    for token in TOKENS:
        history = _unique(histories[token.symbol])
        count = len(_cohort(token, history))
        if count < token.minimum:
            raise RPCError(f"{token.symbol}: only {count} freeze events in fixed windows {token.windows}")
        LOG.info("%s: %d freeze events in %s", token.symbol, count, token.windows)
        histories[token.symbol] = history
    return histories


def _transfer_jobs(token: Token, cohort: list[dict]):
    observed_targets = set()
    stops = [lo - LOOKBACK_BLOCKS for lo, _ in token.windows[1:]] + [HEAD_BLOCK + 1]
    for (lo, hi), stop in zip(token.windows, stops):
        observed_targets.update(log["target"] for log in cohort if lo <= log["block_number"] <= hi)
        targets = sorted(observed_targets)
        for offset in range(0, len(targets), TARGETS_PER_QUERY):
            padded = ["0x" + address[2:].zfill(64) for address in targets[offset:offset + TARGETS_PER_QUERY]]
            for topics in ([TRANSFER_TOPIC, padded], [TRANSFER_TOPIC, None, padded]):
                yield from _jobs(lo - LOOKBACK_BLOCKS, stop - 1, {"address": [token.address], "topics": topics})


def _transfers(histories: dict, pool: ThreadPoolExecutor, evidence: Evidence) -> dict:
    by_address = {token.address: [] for token in TOKENS}
    jobs = (job for token in TOKENS for job in _transfer_jobs(token, _cohort(token, histories[token.symbol])))
    for raw in _fetch(pool, evidence.rpc, jobs, "Transfer census"):
        by_address[raw["address"].lower()].append(decode_transfer(evidence.log(raw)))
    return {token.symbol: _unique(by_address[token.address]) for token in TOKENS}


def transfer_windows(freeze: dict, end: tuple[int, int, int], transfers: list[dict]) -> dict:
    windows: dict[str, list[dict]] = {window: [] for window in TRANSFER_WINDOWS}
    block = freeze["block_number"]
    target = freeze["target"]
    freeze_pos = position(freeze)
    for move in transfers:
        pos = position(move)
        if move["amount_raw"] <= 0 or pos[0] < block - LOOKBACK_BLOCKS or pos >= end:
            continue
        if pos < freeze_pos:
            if move["from"] == target and move["to"] != ZERO_ADDR:
                key = "same_block_out" if pos[0] == block else "pre_20_block_out"
                windows[key].append(move)
            if move["to"] == target:
                key = "same_block_pre_in" if pos[0] == block else "pre_20_block_in"
                windows[key].append(move)
        elif pos > freeze_pos and move["to"] == target and move["from"] != ZERO_ADDR:
            windows["post_freeze_in"].append(move)
            if pos[0] <= block + FOLLOWUP_BLOCKS:
                windows["post_freeze_50k_in"].append(move)
    return windows


def _pyusd_burns(history: list[dict], transfers: list[dict], targets: set[str]) -> dict:
    wipes = defaultdict(list)
    burns = defaultdict(list)
    for log in history:
        if log["kind"] == "destroy" and log["target"] in targets:
            wipes[log["tx_hash"], log["target"]].append(log)
    for move in transfers:
        if move["to"] == ZERO_ADDR and (move["tx_hash"], move["from"]) in wipes:
            burns[move["tx_hash"], move["from"]].append(move)
    paired = {}
    for key, events in wipes.items():
        candidates = burns[key]
        # A pre-cohort wipe may fall outside the Transfer query window.
        if len(candidates) == len(events):
            for wipe, burn in zip(events, candidates):
                if position(wipe) < position(burn):
                    paired[position(wipe)] = burn
    return paired


def _event_rows(token: Token, history: list[dict], transfers: list[dict]) -> list[dict]:
    cohort = _cohort(token, history)
    targets = {freeze["target"] for freeze in cohort}
    by_target = defaultdict(list)
    transfers_by_target = defaultdict(list)
    for log in history:
        by_target[log["target"]].append(log)
    for move in transfers:
        for target in {move["from"], move["to"]} & targets:
            transfers_by_target[target].append(move)
    burns = _pyusd_burns(history, transfers, targets) if token.symbol == "PYUSD" else {}
    rows = []
    for freeze in cohort:
        target = freeze["target"]
        changes = [log for log in by_target[target] if position(log) > position(freeze)]
        terminal = next((log for log in changes if log["kind"] in ("freeze", "unfreeze")), None)
        end = position(terminal) if terminal else HEAD_END
        destructions = []
        for log in changes:
            if position(log) >= end:
                break
            if log["kind"] != "destroy":
                continue
            destruction = {**log, "blocks_since_freeze": log["block_number"] - freeze["block_number"]}
            if token.symbol == "PYUSD":
                burn = burns.get(position(log))
                if burn is None:
                    raise RPCError(f"Missing or ambiguous PYUSD wipe burn Transfer: {log['tx_hash']}")
                destruction.update(amount_raw=burn["amount_raw"], burn_transfer=burn)
            destructions.append(destruction)
        rows.append({
            "token": token.symbol, "token_id": token.token_id, "contract_address": token.address,
            "paradigm": token.paradigm, "decimals": DECIMALS, "target": target,
            "freeze_block": freeze["block_number"], "freeze_tx_hash": freeze["tx_hash"],
            "freeze_tx_index": freeze["tx_index"], "freeze_log_index": freeze["log_index"],
            "freeze_block_hash": freeze["block_hash"], "freeze_timestamp": freeze["block_timestamp"],
            "freeze_event": freeze,
            "active_end_pos": list(end), "active_end_event": terminal,
            **transfer_windows(freeze, end, transfers_by_target[target]),
            "destructions": destructions,
        })
    return rows


def collect_mainnet_dataset(output_path: Path | str | None = None) -> Dict[str, Any]:
    """Fetch the complete fixed-head census before publishing verified JSON files."""
    path = Path(output_path) if output_path is not None else DATA_DIR / DATASET_NAME
    rpc = MainnetRPC()
    rpc.check_available()
    evidence = Evidence(rpc)
    rows = []
    with ThreadPoolExecutor(max_workers=8) as pool:
        histories = _census(pool, evidence)
        transfers = _transfers(histories, pool, evidence)
        for token in TOKENS:
            rows.extend(_event_rows(token, histories[token.symbol], transfers[token.symbol]))
    rows.sort(key=lambda row: position(row["freeze_event"]))
    dataset = {
        "schema_version": 1,
        "metadata": {
            "network": "ethereum-mainnet", "chain_id": 1, "head_block": HEAD_BLOCK,
            "freeze_cutoff_block": FREEZE_CUTOFF_BLOCK, "pre_freeze_blocks": LOOKBACK_BLOCKS,
            "post_freeze_blocks": FOLLOWUP_BLOCKS, "source_method": "eth_getLogs",
            "rpc_endpoints": [url for url, _ in RPC_ENDPOINTS if url in rpc.sources],
            "census_windows": {token.symbol: [list(window) for window in token.windows] for token in TOKENS},
            "window_starts": {token.symbol: token.windows[0][0] for token in TOKENS},
            "classic_case": dict(CLASSIC_CASE),
            "amount_convention": "Integer token base units (6 decimals)",
        },
        "total_events": len(rows), "lifecycle": histories, "events": rows,
    }
    from .analyzer import _publish_collection

    _publish_collection(dataset, path)
    return dataset


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")
    try:
        dataset = collect_mainnet_dataset(args.output)
    except (RPCError, ValueError, OSError) as exc:
        parser.exit(1, f"Forensics collection failed: {exc}\n")
    print(json.dumps({"total_events": dataset["total_events"], "output": str(args.output or DATA_DIR / DATASET_NAME)}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

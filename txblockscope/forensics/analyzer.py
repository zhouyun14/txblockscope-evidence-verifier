"""Verify the frozen mainnet census and summarize its chain evidence offline."""

from __future__ import annotations

import argparse
from collections import Counter, defaultdict
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
from statistics import mean, median
from typing import Any, Dict, List

from .collector import (
    CLASSIC_CASE, DATA_DIR, DATASET_NAME, DECIMALS, FOLLOWUP_BLOCKS,
    FREEZE_CUTOFF_BLOCK, HEAD_BLOCK, HEAD_END, LOOKBACK_BLOCKS, MANIFEST_NAME,
    RPC_ENDPOINTS, SUMMARY_NAME, TOKENS, TRANSFER_WINDOWS, ZERO_ADDR, Token,
    _cohort, decode_lifecycle, decode_transfer, position, transfer_windows,
)


ADDRESS = re.compile(r"0x[0-9a-f]{40}")
HASH = re.compile(r"0x[0-9a-f]{64}")
HEX_DATA = re.compile(r"0x(?:[0-9a-f]{2})*")
SHA256 = re.compile(r"[0-9a-f]{64}")
TOKEN_BY_SYMBOL = {token.symbol: token for token in TOKENS}
OUT_WINDOWS = ("pre_20_block_out", "same_block_out")


def _matches(value: Any, pattern: re.Pattern) -> bool:
    return isinstance(value, str) and pattern.fullmatch(value) is not None


def _uint(value: Any) -> bool:
    return type(value) is int and value >= 0


def _canonical(log: dict) -> tuple:
    return (log["block_hash"], log["block_timestamp"], log["tx_index"], log["tx_hash"],
            log["contract_address"], tuple(log["topics"]), log["data"])


class LogChecks:
    def __init__(self) -> None:
        self.blocks: dict[int, tuple[str, int]] = {}
        self.transactions: dict[tuple[int, int], str] = {}
        self.logs: dict[tuple[int, int], tuple] = {}

    def validate(self, log: Any, token: Token, *, transfer: bool = False) -> str | None:
        if not isinstance(log, dict):
            return "expected a log object"
        if not all(_uint(log.get(key)) for key in ("block_number", "block_timestamp", "tx_index", "log_index")):
            return "invalid block number, timestamp, transaction index or log index"
        if not (0 < log["block_timestamp"] and log["block_number"] <= HEAD_BLOCK
                and log["tx_index"] < HEAD_END[1] and log["log_index"] < HEAD_END[2]):
            return "log outside the observation bounds"
        if not all(_matches(log.get(key), HASH) for key in ("block_hash", "tx_hash")):
            return "invalid block or transaction hash"
        if log.get("contract_address") != token.address or not _matches(log.get("data"), HEX_DATA):
            return "invalid token contract or log data"
        topics = log.get("topics")
        if not isinstance(topics, list) or not topics or not all(_matches(topic, HASH) for topic in topics):
            return "invalid ABI topics"
        try:
            decoded = decode_transfer(log) if transfer else decode_lifecycle(token, log)
        except (ValueError, StopIteration):
            return "unrecognized or malformed ABI event"
        fields = ("from", "to", "amount_raw") if transfer else ("target", "event", "kind")
        if not transfer and token.symbol == "USDT" and decoded["kind"] == "destroy":
            fields += ("amount_raw",)
        if any(type(log.get(key)) is not type(decoded[key]) or log[key] != decoded[key] for key in fields):
            return "decoded fields differ from ABI log evidence"
        block, tx_index, log_index = position(log)
        block_identity = log["block_hash"], log["block_timestamp"]
        log_identity = _canonical(log)
        if (self.blocks.setdefault(block, block_identity) != block_identity
                or self.transactions.setdefault((block, tx_index), log["tx_hash"]) != log["tx_hash"]
                or self.logs.setdefault((block, log_index), log_identity) != log_identity):
            return "conflicting block, transaction or log evidence"
        return None


def _ordered(logs: list[dict]) -> bool:
    positions = [position(log) for log in logs]
    return all(left < right for left, right in zip(positions, positions[1:]))


def _metadata_errors(dataset: dict) -> list[str]:
    metadata = dataset.get("metadata")
    expected = {
        "network": "ethereum-mainnet", "chain_id": 1, "head_block": HEAD_BLOCK,
        "freeze_cutoff_block": FREEZE_CUTOFF_BLOCK, "pre_freeze_blocks": LOOKBACK_BLOCKS,
        "post_freeze_blocks": FOLLOWUP_BLOCKS, "source_method": "eth_getLogs", "classic_case": CLASSIC_CASE,
    }
    if not isinstance(metadata, dict) or any(
        type(metadata.get(key)) is not type(value) or metadata[key] != value for key, value in expected.items()
    ):
        return ["invalid Ethereum mainnet census metadata"]
    sources = metadata.get("rpc_endpoints")
    endpoints = dict(RPC_ENDPOINTS)
    if (not isinstance(sources, list) or not sources
            or any(not isinstance(url, str) or url not in endpoints for url in sources)
            or len(set(sources)) != len(sources)):
        return ["invalid mainnet RPC provenance"]
    windows = {token.symbol: [list(window) for window in token.windows] for token in TOKENS}
    starts = {token.symbol: token.windows[0][0] for token in TOKENS}
    if metadata.get("census_windows") != windows or metadata.get("window_starts") != starts:
        return ["invalid per-token census windows or lifecycle starts"]
    return []


def _lifecycle_index(dataset: dict, checks: LogChecks, errors: list[str]) -> dict:
    histories = dataset.get("lifecycle")
    if not isinstance(histories, dict) or set(histories) != set(TOKEN_BY_SYMBOL):
        errors.append("missing per-token lifecycle logs")
        return {}
    indexed = defaultdict(list)
    for token in TOKENS:
        logs = histories[token.symbol]
        if not isinstance(logs, list):
            errors.append(f"{token.symbol}: invalid lifecycle list")
            continue
        valid = []
        start = dataset["metadata"]["window_starts"][token.symbol]
        for idx, log in enumerate(logs):
            problem = checks.validate(log, token)
            if problem or log["block_number"] < start:
                errors.append(f"{token.symbol} lifecycle[{idx}]: {problem or 'before census start'}")
            else:
                valid.append(log)
                indexed[token.symbol, log["target"]].append(log)
        if not _ordered(valid):
            errors.append(f"{token.symbol}: unordered or duplicate lifecycle logs")
        freezes = _cohort(token, valid)
        if len(freezes) < token.minimum:
            errors.append(f"{token.symbol}: {len(freezes)} lifecycle freezes, expected at least {token.minimum}")
    return indexed


def _check_destructions(row: dict, expected: list[dict], token: Token, checks: LogChecks) -> str | None:
    destructions = row.get("destructions")
    if not isinstance(destructions, list) or len(destructions) != len(expected):
        return "destruction list differs from active lifecycle"
    burn_positions = set()
    for record, evidence in zip(destructions, expected):
        if not isinstance(record, dict) or any(record.get(key) != val for key, val in evidence.items()):
            return "destruction differs from lifecycle log"
        blocks = record.get("blocks_since_freeze")
        if not _uint(blocks) or blocks != record["block_number"] - row["freeze_block"]:
            return "invalid destruction block interval"
        if not _uint(record.get("amount_raw")):
            return "invalid destruction amount"
        if token.symbol == "PYUSD":
            burn = record.get("burn_transfer")
            problem = checks.validate(burn, token, transfer=True)
            if problem:
                return f"invalid PYUSD burn Transfer: {problem}"
            if (burn["from"] != row["target"] or burn["to"] != ZERO_ADDR
                    or burn["tx_hash"] != record["tx_hash"] or position(burn)[:2] != position(record)[:2]
                    or position(burn) <= position(record) or position(burn) in burn_positions
                    or burn["amount_raw"] != record["amount_raw"]):
                return "PYUSD wipe and burn Transfer disagree"
            burn_positions.add(position(burn))
    return None


def _check_windows(row: dict, freeze: dict, end: tuple, token: Token, checks: LogChecks) -> list[str]:
    moves = {}
    for key in TRANSFER_WINDOWS:
        logs = row.get(key)
        if not isinstance(logs, list):
            return [f"missing or invalid {key} list"]
        for log in logs:
            problem = checks.validate(log, token, transfer=True)
            if problem:
                return [f"{key}: {problem}"]
            moves[position(log)] = log
    expected = transfer_windows(freeze, end, [moves[pos] for pos in sorted(moves)])
    errors = [f"{key} differs from its ordered evidence window" for key in TRANSFER_WINDOWS
              if row[key] != expected[key]]
    if token.symbol in ("USDC", "PYUSD") and (row["post_freeze_in"] or row["post_freeze_50k_in"]):
        errors.append(f"{token.symbol} contains a nonzero post-freeze inbound transfer")
    return errors


def _validate_dataset(dataset: Any) -> list[str]:
    if not isinstance(dataset, dict) or type(dataset.get("schema_version")) is not int or dataset["schema_version"] != 1:
        return ["invalid forensics dataset schema version"]
    errors = _metadata_errors(dataset)
    if errors:
        return errors
    rows = dataset.get("events")
    if not isinstance(rows, list) or not _uint(dataset.get("total_events")) or dataset["total_events"] != len(rows):
        return ["invalid events list or total_events"]
    if len(rows) < 120:
        errors.append(f"mainnet sample has {len(rows)} events, expected at least 120")
    checks = LogChecks()
    histories = _lifecycle_index(dataset, checks, errors)
    census = {position(log): log for (symbol, _), history in histories.items()
              for log in _cohort(TOKEN_BY_SYMBOL[symbol], history)}
    seen = []
    case_found = False
    for idx, row in enumerate(rows):
        label = f"events[{idx}]"
        if not isinstance(row, dict) or not isinstance(row.get("token"), str):
            errors.append(f"{label}: missing token")
            continue
        token = TOKEN_BY_SYMBOL.get(row["token"])
        if (token is None or row.get("token_id") != token.token_id or row.get("paradigm") != token.paradigm
                or row.get("contract_address") != token.address or row.get("decimals") != DECIMALS
                or not _uint(row.get("decimals")) or not _matches(row.get("target"), ADDRESS)):
            errors.append(f"{label}: invalid token metadata or target address")
            continue
        freeze = row.get("freeze_event")
        problem = checks.validate(freeze, token)
        if problem:
            errors.append(f"{label}: {problem}")
            continue
        freeze_pos = position(freeze)
        fields = {
            "freeze_block": freeze["block_number"], "freeze_tx_index": freeze["tx_index"],
            "freeze_log_index": freeze["log_index"], "freeze_tx_hash": freeze["tx_hash"],
            "freeze_timestamp": freeze["block_timestamp"], "freeze_block_hash": freeze["block_hash"],
            "target": freeze["target"],
        }
        if freeze != census.get(freeze_pos) or any(
            type(row.get(key)) is not type(val) or row[key] != val for key, val in fields.items()
        ):
            errors.append(f"{label}: freeze fields differ from the census log")
            continue
        seen.append(freeze_pos)
        later = [log for log in histories[token.symbol, row["target"]] if position(log) > freeze_pos]
        terminal = next((log for log in later if log["kind"] in ("freeze", "unfreeze")), None)
        end = position(terminal) if terminal else HEAD_END
        if (row.get("active_end_event", False) != terminal or row.get("active_end_pos") != list(end)
                or not all(_uint(value) for value in row["active_end_pos"])):
            errors.append(f"{label}: active interval does not end at the first lifecycle boundary")
        window_errors = _check_windows(row, freeze, end, token, checks)
        errors.extend(f"{label}: {error}" for error in window_errors)
        expected = [log for log in later if log["kind"] == "destroy" and position(log) < end]
        problem = _check_destructions(row, expected, token, checks)
        if problem:
            errors.append(f"{label}: {problem}")
        if (row["freeze_tx_hash"] == CLASSIC_CASE["freeze_tx_hash"] and row["token"] == "USDC"
                and row["target"] == CLASSIC_CASE["target"] and not window_errors):
            case_found = case_found or (
                row["freeze_block"] == CLASSIC_CASE["freeze_block"]
                and row["freeze_tx_index"] == CLASSIC_CASE["freeze_tx_index"]
                and any(log["tx_hash"] == CLASSIC_CASE["transfer_tx_hash"]
                        and log["tx_index"] == CLASSIC_CASE["transfer_tx_index"]
                        and log["amount_raw"] == CLASSIC_CASE["amount_raw"]
                        for log in row["same_block_pre_in"])
            )
    if seen != sorted(census):
        errors.append("events do not cover the full ordered freeze census exactly once")
    if not case_found:
        errors.append("classic USDC same-block case at 26302175 is missing or inconsistent")
    return errors


def _json_bytes(data: dict) -> bytes:
    return (json.dumps(data, ensure_ascii=False, indent=2, allow_nan=False) + "\n").encode("utf-8")


def _digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _paths(dataset_path: Path | str | None, summary_path: Path | str | None) -> tuple[Path, Path, Path]:
    dataset = Path(dataset_path) if dataset_path is not None else DATA_DIR / DATASET_NAME
    summary = Path(summary_path) if summary_path is not None else dataset.with_name(SUMMARY_NAME)
    manifest = dataset.with_name(MANIFEST_NAME)
    if len({p.resolve() for p in (dataset, summary, manifest)}) != 3:
        raise ValueError("Forensics data, summary and manifest must use distinct paths")
    return dataset, summary, manifest


def _manifest_key(path: Path, manifest: Path) -> str:
    try:
        return Path(os.path.relpath(path.resolve(), manifest.parent.resolve())).as_posix()
    except ValueError:
        return path.resolve().as_posix()


def _read_manifest(path: Path) -> dict:
    manifest = json.loads(path.read_bytes())
    if (not isinstance(manifest, dict) or manifest.get("algorithm") != "SHA-256"
            or not isinstance(manifest.get("generated_at"), str) or not manifest["generated_at"]):
        raise ValueError(f"Invalid SHA-256 manifest: {path}")
    files = manifest.get("files")
    if (not isinstance(files, dict) or len(files) != 2
            or any(not name or not _matches(digest, SHA256) for name, digest in files.items())):
        raise ValueError(f"Invalid SHA-256 files map: {path}")
    return files


def _require_hash(path: Path, raw: bytes, manifest: Path, files: dict) -> None:
    if files.get(_manifest_key(path, manifest)) != _digest(raw):
        raise ValueError(f"SHA-256 mismatch or missing entry on {path.name}")


def verify_mainnet_dataset(dataset: Dict[str, Any], manifest_path: Path | str | None = None) -> List[str]:
    """Return ABI, census, case and on-disk SHA-256 integrity errors."""
    errors = _validate_dataset(dataset)
    manifest = Path(manifest_path) if manifest_path is not None else DATA_DIR / MANIFEST_NAME
    try:
        files = _read_manifest(manifest)
        found = False
        for name, digest in files.items():
            path = manifest.parent / name
            try:
                raw = path.read_bytes()
                if _digest(raw) != digest:
                    errors.append(f"SHA-256 mismatch on {path.name}")
                value = json.loads(raw)
                if isinstance(value, dict) and "lifecycle" in value and "events" in value:
                    found = True
                    if value != dataset:
                        errors.append(f"Supplied dataset differs from {path.name} in the manifest")
            except (OSError, ValueError) as exc:
                errors.append(f"Cannot verify {path.name}: {exc}")
        if not found:
            errors.append("SHA-256 manifest has no mainnet freeze dataset")
    except (OSError, ValueError) as exc:
        errors.append(f"Cannot verify SHA-256 manifest: {exc}")
    return errors


def _require_valid(dataset: dict) -> None:
    errors = _validate_dataset(dataset)
    if errors:
        raise ValueError("Invalid forensics dataset:\n" + "\n".join(errors))


def _stats(rows: list[dict], windows: tuple[str, ...]) -> dict:
    logs = {position(log): log for row in rows for key in windows for log in row[key]}
    raw = sum(log["amount_raw"] for log in logs.values())
    return {
        "events": sum(any(row[key] for key in windows) for row in rows),
        "tx_count": len({log["tx_hash"] for log in logs.values()}),
        "log_count": len(logs), "amount_raw": raw, "usd": raw / 10 ** DECIMALS,
    }


def _associations(rows: list[dict]) -> list[dict]:
    descriptions = {
        "same_block_out": ("同块冻结前转出", "转出日志在同一区块内先于冻结日志。"),
        "pre_20_block_out": ("临近区块冻结前转出", "转出发生在冻结前 20 个区块内，日志可核验资金流和顺序。"),
        "post_freeze_in": ("冻结期入账锁死", "入账发生在冻结之后、下一次解冻或重复冻结之前。"),
        "destructions": ("冻结期清退销毁", "发行方在有效冻结区间内执行链上销毁。"),
    }
    choices = defaultdict(list)
    classic = None
    for row in rows:
        groups = [(key, category, note, row[key]) for key, (category, note) in descriptions.items()]
        if row["freeze_tx_hash"] == CLASSIC_CASE["freeze_tx_hash"] and row["target"] == CLASSIC_CASE["target"]:
            matching = [log for log in row["same_block_pre_in"] if log["tx_hash"] == CLASSIC_CASE["transfer_tx_hash"]
                        and log["amount_raw"] == CLASSIC_CASE["amount_raw"]]
            groups.append(("classic", "同块冻结前入账", "以太坊主网区块 26302175（0x19156df）中，"
                           "交易索引 1 入账 33,005.117139 USDC，交易索引 188 冻结。", matching))
        for key, category, note, logs in groups:
            for log in logs:
                case = {field: row[field] for field in (
                    "token", "target", "freeze_block", "freeze_tx_index", "freeze_log_index", "freeze_tx_hash",
                )}
                case.update(category=category, note=note, transfer_block=log["block_number"],
                            transfer_tx_index=log["tx_index"], transfer_log_index=log["log_index"],
                            transfer_tx_hash=log["tx_hash"], amount_raw=log["amount_raw"],
                            amount_usd=log["amount_raw"] / 10 ** DECIMALS,
                            freeze_etherscan_url=f"https://etherscan.io/tx/{row['freeze_tx_hash']}",
                            transfer_etherscan_url=f"https://etherscan.io/tx/{log['tx_hash']}",
                            amount_units=log["amount_raw"], block_delta=log["block_number"] - row["freeze_block"])
                if key == "destructions":
                    case.update(event=log["event"], note=f"{note} 链上事件为 {log['event']}。")
                if key == "classic":
                    classic = case
                else:
                    choices[key, row["token"]].append(case)
    result = [classic]
    seen = {(classic["transfer_tx_hash"], classic["transfer_log_index"])}
    groups = [sorted(group, key=lambda c: (-c["amount_raw"], c["transfer_block"], c["transfer_log_index"]))
              for group in choices.values()]
    ranks = max(map(len, groups), default=0)
    for rank in range(ranks):
        for group in groups:
            if rank < len(group):
                case = group[rank]
                key = case["transfer_tx_hash"], case["transfer_log_index"]
                if key not in seen:
                    result.append(case)
                    seen.add(key)
                    if len(result) == 12:
                        return result
    return result


def _same_block_races(cohort: list[dict]) -> list[dict]:
    details = []
    for row in cohort:
        for window, direction in (("same_block_out", "out"), ("same_block_pre_in", "in")):
            for move in row[window]:
                details.append({
                    "direction": direction, "target": row["target"], "freeze_block": row["freeze_block"],
                    "freeze_tx_index": row["freeze_tx_index"], "freeze_tx_hash": row["freeze_tx_hash"],
                    "freeze_log_index": row["freeze_log_index"], "transfer_tx_index": move["tx_index"],
                    "transfer_tx_hash": move["tx_hash"], "transfer_log_index": move["log_index"],
                    "amount_usd": move["amount_raw"] / 10 ** DECIMALS,
                })
    return sorted(details, key=lambda item: (item["freeze_block"], item["freeze_log_index"],
                                             item["transfer_log_index"], item["direction"]))


def _summarize(dataset: dict, dataset_hash: str) -> dict:
    rows = dataset["events"]
    by_token = []
    counts = Counter(row["token"] for row in rows)
    for token in TOKENS:
        cohort = [row for row in rows if row["token"] == token.symbol]
        escape = _stats(cohort, OUT_WINDOWS)
        inbound = _stats(cohort, ("post_freeze_in",))
        followup = _stats(cohort, ("post_freeze_50k_in",))
        destroyed = _stats(cohort, ("destructions",))
        destruction_delays = [log["blocks_since_freeze"] for row in cohort for log in row["destructions"]]
        window_stats = {}
        for window in ("pre_20_block_out", "same_block_out", "same_block_pre_in"):
            stats = _stats(cohort, (window,))
            window_stats.update({f"{window}_{key}": stats[key] for key in ("events", "tx_count", "usd")})
        by_token.append({
            "token": token.symbol, "token_id": token.token_id, "paradigm": token.paradigm,
            "contract_address": token.address,
            "events": counts[token.symbol], "unique_targets": len({row["target"] for row in cohort}),
            "block_min": cohort[0]["freeze_block"], "block_max": cohort[-1]["freeze_block"],
            **window_stats,
            "same_block_race_events": sum(bool(row["same_block_out"] or row["same_block_pre_in"]) for row in cohort),
            "same_block_race_details": _same_block_races(cohort),
            "escape_events": escape["events"], "escape_tx_count": escape["tx_count"],
            "escape_transfer_count": escape["log_count"], "escape_amount_raw": escape["amount_raw"],
            "escape_usd": escape["usd"], "post_freeze_in_events": inbound["events"],
            "post_freeze_in_tx_count": inbound["tx_count"], "post_freeze_in_transfer_count": inbound["log_count"],
            "post_freeze_in_amount_raw": inbound["amount_raw"], "post_freeze_in_usd": inbound["usd"],
            "post_freeze_50k_in_events": followup["events"], "post_freeze_50k_in_tx_count": followup["tx_count"],
            "post_freeze_50k_in_transfer_count": followup["log_count"],
            "post_freeze_50k_in_amount_raw": followup["amount_raw"], "post_freeze_50k_in_usd": followup["usd"],
            "remediated_events": destroyed["events"], "destroyed_count": destroyed["log_count"],
            "destroyed_amount_raw": destroyed["amount_raw"], "destroyed_usd": destroyed["usd"],
            "destruction_rate_pct": round(100.0 * destroyed["events"] / len(cohort), 2),
            "median_destroy_delay_blocks": round(float(median(destruction_delays)), 1) if destruction_delays else None,
            "mean_destroy_delay_blocks": round(float(mean(destruction_delays)), 1) if destruction_delays else None,
            "unfrozen_count": sum(1 for row in cohort if row["active_end_event"]
                                  and row["active_end_event"]["kind"] == "unfreeze"),
        })
    return {
        "schema_version": 1, "dataset_sha256": dataset_hash, "metadata": dataset["metadata"],
        "collection_metadata": {**dataset["metadata"], "classic_usdc_case_verified": True},
        "verification_ok": True,
        "usd_convention": "Nominal USD at one unit of stablecoin per USD",
        "total_events": len(rows), "by_token": by_token,
        "pre_or_same_block_escape_events": sum(item["escape_events"] for item in by_token),
        "pre_or_same_block_escape_tx_count": sum(item["escape_tx_count"] for item in by_token),
        "total_pre_or_same_block_escape_usd": sum(item["escape_amount_raw"] for item in by_token) / 10 ** DECIMALS,
        "same_block_race_events": sum(item["same_block_race_events"] for item in by_token),
        "same_block_outgoing_escape_events": sum(item["same_block_out_events"] for item in by_token),
        "same_block_incoming_pre_freeze_events": sum(item["same_block_pre_in_events"] for item in by_token),
        "post_freeze_incoming_affected_events": sum(item["post_freeze_in_events"] for item in by_token),
        "post_freeze_incoming_total_tx_count": sum(item["post_freeze_in_tx_count"] for item in by_token),
        "total_post_freeze_trapped_usd": sum(item["post_freeze_in_amount_raw"] for item in by_token) / 10 ** DECIMALS,
        "post_freeze_50k_affected_events": sum(item["post_freeze_50k_in_events"] for item in by_token),
        "post_freeze_50k_tx_count": sum(item["post_freeze_50k_in_tx_count"] for item in by_token),
        "total_post_freeze_50k_trapped_usd": sum(item["post_freeze_50k_in_amount_raw"] for item in by_token) / 10 ** DECIMALS,
        "remediated_events": sum(item["remediated_events"] for item in by_token),
        "total_remediated_usd": sum(item["destroyed_amount_raw"] for item in by_token) / 10 ** DECIMALS,
        "notable_cases": _associations(rows),
    }


def _publish_summary(dataset: dict, data_raw: bytes, dataset_path: Path, summary_path: Path,
                     manifest_path: Path) -> dict:
    data_hash = _digest(data_raw)
    summary = _summarize(dataset, data_hash)
    summary_raw = _json_bytes(summary)
    manifest = {
        "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"), "algorithm": "SHA-256",
        "files": {_manifest_key(dataset_path, manifest_path): data_hash,
                  _manifest_key(summary_path, manifest_path): _digest(summary_raw)},
    }
    summary_path.parent.mkdir(parents=True, exist_ok=True)
    summary_path.write_bytes(summary_raw)
    manifest_path.write_bytes(_json_bytes(manifest))
    return summary


def _publish_collection(dataset: dict, output_path: Path) -> None:
    dataset_path, summary_path, manifest_path = _paths(output_path, None)
    _require_valid(dataset)
    raw = _json_bytes(dataset)
    dataset_path.parent.mkdir(parents=True, exist_ok=True)
    dataset_path.write_bytes(raw)
    _publish_summary(dataset, raw, dataset_path, summary_path, manifest_path)


def analyze_mainnet_dataset(dataset_path: Path | str | None = None,
                            summary_path: Path | str | None = None) -> Dict[str, Any]:
    """Validate the source dataset and write its deterministic offline summary."""
    data, summary, manifest = _paths(dataset_path, summary_path)
    raw = data.read_bytes()
    if manifest.exists():
        _require_hash(data, raw, manifest, _read_manifest(manifest))
    dataset = json.loads(raw)
    _require_valid(dataset)
    return _publish_summary(dataset, raw, data, summary, manifest)


def load_or_analyze_forensics(dataset_path: Path | str | None = None,
                              summary_path: Path | str | None = None,
                              force_recompute: bool = False) -> Dict[str, Any]:
    """Load an authenticated cached summary or rebuild it from local evidence."""
    data, summary, manifest = _paths(dataset_path, summary_path)
    if force_recompute or not summary.exists():
        return analyze_mainnet_dataset(data, summary)
    files = _read_manifest(manifest)
    raw = data.read_bytes()
    summary_raw = summary.read_bytes()
    _require_hash(data, raw, manifest, files)
    _require_hash(summary, summary_raw, manifest, files)
    dataset = json.loads(raw)
    _require_valid(dataset)
    result = json.loads(summary_raw)
    if (not isinstance(result, dict) or result.get("dataset_sha256") != _digest(raw)
            or result.get("metadata") != dataset["metadata"] or result.get("total_events") != dataset["total_events"]):
        raise ValueError("Cached forensics summary does not match the verified dataset")
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dataset", type=Path)
    parser.add_argument("--summary", type=Path)
    parser.add_argument("--force-recompute", action="store_true")
    args = parser.parse_args()
    try:
        result = load_or_analyze_forensics(args.dataset, args.summary, args.force_recompute)
    except (OSError, ValueError) as exc:
        parser.exit(1, f"Forensics analysis failed: {exc}\n")
    print(json.dumps(result, ensure_ascii=True, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

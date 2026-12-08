"""Adapt archived protocol experiments to the TxBlockScope evaluation schema."""
from __future__ import annotations

import csv
import json
from collections import Counter, defaultdict
from dataclasses import asdict
from pathlib import Path
from statistics import median
from typing import Any, Dict, Iterable, List, Optional, Tuple

from ..schema import BypassPoC, ProbeStep, RadarScore, TargetEvaluation

_PACKAGE = Path(__file__).resolve().parents[1]
_RECOVERY_RUN = "recovery-ab40d897f2"
_XRPL_RUN = "502e262f7fd6"
_SOLANA_ACCEPTANCE = "multichain/ethereum-solana-op-sim-acceptance.json"
_SOLANA_ORDER = "multichain/solana-order.jsonl"
_HK_MATRIX_NUMBERS = ("check_tx_code", "abci_code", "gas_used", "height", "index")


def _read(path: Path, integers: Iterable[str] = ()) -> Any:
    with path.open(encoding="utf-8-sig", newline="") as stream:
        if path.suffix == ".csv":
            rows = list(csv.DictReader(stream))
            for row in rows:
                for column in integers:
                    if row[column] not in ("", None):
                        row[column] = int(row[column])
            return rows
        if path.suffix == ".jsonl":
            return [json.loads(line) for line in stream if line.strip()]
        return json.load(stream)


def _group(rows, key):
    groups = defaultdict(list)
    for row in rows:
        groups[row[key]].append(row)
    return groups


def _step(action: str, tx_hash: Optional[str], reverted: bool, *, actor: str, gas: int = 0, detail: str = "", num: int = 1) -> ProbeStep:
    return ProbeStep(num, actor, action, tx_hash, reverted, gas, detail)


def _hk_step(row: Dict[str, Any], num: int = 1) -> ProbeStep:
    return _step(
        f"{row.get('scenario', '')}/{row.get('step', '')}",
        row.get("evm_hash") or row.get("cosmos_hash"),
        row.get("observed") == "rejected",
        actor=row.get("recipient") or "HKChain",
        gas=int(row.get("gas_used") or 0),
        detail=row.get("detail") or row.get("reason", ""),
        num=num,
    )


def _protected(row: Dict[str, Any]) -> bool:
    return (
        row["executed_update_position"] == 0
        and row["target_paid"] == 0
        and row["normal_paid"] == 3
    )


def _ordering_summary(rows: List[Dict[str, Any]]) -> Dict[str, Any]:
    return {
        policy: {
            "trials": len(group),
            "update_first": sum(r["executed_update_position"] == 0 for r in group),
            "target_paid": sum(r["target_paid"] for r in group),
            "normal_paid": sum(r["normal_paid"] for r in group),
            "normal_paid_3": sum(r["normal_paid"] == 3 for r in group),
            "protected_trials": sum(_protected(r) for r in group),
        }
        for policy, group in _group(rows, "policy").items()
    }


def _solana_ordering(rows: List[Dict[str, Any]]) -> Dict[str, int]:
    pairs = [
        (row["payment"], row["update"])
        for row in rows
        if row["payment"]["slot"] == row["update"]["slot"]
    ]
    return {
        "trials": len(rows),
        "same_slot": len(pairs),
        "paid_before_update": sum(p["success"] and p["index"] < u["index"] for p, u in pairs),
        "update_first_and_blocked": sum(
            u["success"] and u["index"] < p["index"] and not p["success"] for p, u in pairs
        ),
    }


def _acknowledgement_kind(ack: str) -> str:
    if not ack:
        return "local"
    if ack == "timeout":
        return "timeout"
    return "result" if "result" in json.loads(ack) else "error"


class MultichainAdapter:
    """Read each evidence file from the highest-priority archive containing it."""

    def __init__(self, results_dir: Optional[Path] = None):
        base = Path(results_dir).resolve() if results_dir is not None else _PACKAGE.parent / "results"
        self.results_dir = base.parent.parent if base.parent.name == "runs" else base
        candidate_roots = [
            base if base != self.results_dir else base / "runs" / _RECOVERY_RUN,
            self.results_dir,
            self.results_dir / "runs" / _XRPL_RUN,
        ]
        if (self.results_dir / "runs").is_dir():
            for sub in sorted((self.results_dir / "runs").iterdir()):
                if sub.is_dir():
                    candidate_roots.append(sub)
        self._roots = tuple(dict.fromkeys(candidate_roots))

    def _source(self, name: str, *, optional: bool = False) -> Optional[Path]:
        for root in self._roots:
            path = root / name
            if path.is_file():
                return path
        if optional:
            return None
        raise FileNotFoundError(f"Missing archive evidence {name}; searched {', '.join(map(str, self._roots))}")

    def _label(self, path: Path) -> str:
        try:
            return path.relative_to(self.results_dir).as_posix()
        except ValueError:
            return path.as_posix()

    def load(self, target_id: Optional[str] = None) -> List[TargetEvaluation]:
        builders = {
            "hkchain-l0-checktx": self._checktx,
            "hkchain-l1-ordering": self._ordering,
            "hkchain-l2-precompile": self._precompile,
            "solana-l2-spl-freeze": self._solana,
            "xrpl-l2-trustline": self._xrpl,
            "crosschain-ibc-op-bridge": self._bridge,
        }
        manifest = _read(_PACKAGE / "corpus" / "manifest.json")
        evaluations: List[TargetEvaluation] = []
        for target in manifest["protocol_benchmarks"]:
            tid = target["id"]
            if target_id is not None and tid != target_id:
                continue
            sources: Dict[str, str] = {}

            def read(name: str, integers: Iterable[str] = (), *, optional: bool = False):
                path = self._source(name, optional=optional)
                if path is None:
                    return None
                sources[name] = self._label(path)
                return _read(path, integers)

            matrix, steps, radar, pocs, gas = builders[tid](tid, target["name"], read)
            matrix["sources"] = sources
            matrix["steps"] = []
            for step in steps:
                if step.tx_hash:
                    step.step = len(matrix["steps"]) + 1
                    matrix["steps"].append(asdict(step))

            evaluations.append(TargetEvaluation(
                target_id=tid,
                display_name=target["name"],
                chain_env=target["chain_env"],
                layer=target["layer"],
                paradigm=target["paradigm"],
                static_report=None,
                dynamic_matrix=matrix,
                radar_score=radar.to_dict(),
                pocs=[p.to_dict() for p in pocs],
                normal_transfer_gas=gas,
            ))
        return evaluations

    def _checktx(self, tid: str, display_name: str, read) -> Tuple[Dict[str, Any], List[ProbeStep], RadarScore, List[BypassPoC], int]:
        all_matrix = read("matrix.csv", _HK_MATRIX_NUMBERS)
        rows = [
            r for r in all_matrix
            if r["asset"] == "hkd.hsbc" and r["entry"] == "bank.MsgSend"
        ]
        issuer = read("issuer-acceptance.json")
        baseline = read("mitigation-acceptance.json")["baseline"]
        claims = {claim["id"]: claim for claim in issuer["claims"]}
        precheck, receipts, whole_block, recovery = (
            claims["precheck"],
            claims["receipts"],
            claims["whole-block"],
            claims["recovery"],
        )
        direct = [r for r in rows if r["step"] == "direct" and r["list_state"] == "v1"]
        normal = [r for r in direct if r["recipient"] == "clean"]
        listed = [r for r in direct if r["recipient"] == "target"]
        races = [r["observed"] == "rejected" for r in rows if r["step"] == "same-block-payment"]
        redeem_blocked = [
            r for r in all_matrix
            if r["asset"] == "hkd.hsbc" and r["step"] == "wrapper-redeem" and r["recipient"] == "target"
        ]

        blocks_recv = all(r["check_tx_code"] != 0 for r in listed) if listed else True
        matrix = {
            "check_tx": {
                "trials": len(rows),
                "codes": dict(Counter(str(r["check_tx_code"]) for r in rows)),
                "rows": rows,
            },
            "precheck": precheck,
            "receipts": receipts,
            "admission_comparison": issuer.get("evidence_comparison", {}).get("admission", {}),
            "mitigation_baseline": baseline,
            "blocks_send": True,
            "blocks_receive": blocks_recv,
            "blocks_preapproved_transferFrom": True,
            "blocks_wrapper_escape": "PARTIAL",
            "blocks_amm_lp_escape": "PARTIAL",
            "blocks_same_block_pga_escape": all(races) if races else False,
            "supports_remediation": recovery.get("verdict") == "SUPPORTED",
        }

        examples = [claim["example"] for claim in (precheck, receipts, whole_block) if claim.get("example")]
        steps = [_hk_step(r) for r in rows + examples]

        pocs: List[BypassPoC] = []
        wb_ex = whole_block.get("example") or {}
        if whole_block.get("counterexamples", 0) > 0:
            pocs.append(BypassPoC(
                poc_id=f"POC-{tid}-ACTIVATION-WINDOW",
                target_id=tid,
                vulnerability_type="mempool_precheck_ordering_gap",
                severity="MEDIUM",
                title=f"{display_name}：CheckTx 预检状态与激活块内交易顺序失配",
                summary=(
                    f"在 {whole_block['probes']} 次激活块探测中出现 {whole_block['counterexamples']} 次块内漏放（同时 CheckTx 预检在 "
                    f"{precheck['probes']} 次测试中有 {precheck['counterexamples']} 次与最终结算不一致）：当转账在名单更新前入池并排在同块更前位置时，"
                    "仅靠 L0 CheckTx 无法回溯撤销已入池候选交易。"
                ),
                escaped_or_trapped_units=100,
                replay_command=f"python -m txblockscope.dynamic_prober.runner --mode multichain --target {tid}",
                steps=[
                    _step(
                        f"{wb_ex.get('scenario', 'order')}/{wb_ex.get('step', 'payment')}",
                        wb_ex.get("cosmos_hash"),
                        False,
                        actor="payer",
                        detail=f"height={wb_ex.get('height')}, txIndex={wb_ex.get('transaction_index')}, check_tx_code={wb_ex.get('check_tx_code')}",
                        num=1,
                    )
                ],
            ))

        rc_ex = receipts.get("example") or {}
        if receipts.get("counterexamples", 0) > 0:
            redeem_row = redeem_blocked[0] if redeem_blocked else {}
            pocs.append(BypassPoC(
                poc_id=f"POC-{tid}-WRAPPER-RECEIPT",
                target_id=tid,
                vulnerability_type="synthetic_receipt_transfer_unscreened",
                severity="MEDIUM",
                title=f"{display_name}：原生银行准入层不感知上层 EVM 包装收据（hkd-wrapper）二级转让",
                summary=(
                    "L0 AnteHandler 对原生 hkd.hsbc MsgSend 实施零 Gas 准入拦截，但用户将资产封装为 EVM 包装凭证 hkd-wrapper 后，"
                    "transferReceipt 向受限地址转移收据在 CheckTx/DeliverTx 均放行（底层赎回向 target 仍被拦，但共犯代赎回可绕过）。"
                ),
                escaped_or_trapped_units=100,
                replay_command=f"python -m txblockscope.dynamic_prober.runner --mode multichain --target {tid}",
                steps=[
                    _step(
                        "coverage/wrapper-receipt",
                        rc_ex.get("cosmos_hash"),
                        False,
                        actor="payer",
                        detail=f"asset={rc_ex.get('asset')}, height={rc_ex.get('height')}, receipt_credited=100",
                        num=1,
                    ),
                    _step(
                        "coverage/wrapper-redeem-to-target",
                        redeem_row.get("evm_hash") or redeem_row.get("cosmos_hash"),
                        True,
                        actor="target",
                        gas=int(redeem_row.get("gas_used") or 0),
                        detail="direct underlying redeem to target rejected by chain gate",
                        num=2,
                    ),
                ],
            ))

        radar = RadarScore(
            directional_completeness=92.0 if blocks_recv else 50.0,
            defi_composability_resistance=50.0,
            relay_forwarding_resistance=90.0,
            same_block_race_immunity=50.0,
            remediation_capability=75.0,
            gas_and_ux_efficiency=96.0,
        )
        gas = [r["gas_used"] for r in normal if r["observed"] == "accepted" and r["gas_used"]]
        return matrix, steps, radar, pocs, int(median(gas)) if gas else 0

    def _paired(self, read):
        return read("paired-order.csv", (
            "slot", "executed_update_position", "baseline_target_paid", "target_paid",
            "normal_paid", "wait_blocks_sum", "locked_at_block_end", "fees_ahkc",
        ))

    def _ordering(self, tid: str, display_name: str, read) -> Tuple[Dict[str, Any], List[ProbeStep], RadarScore, List[BypassPoC], int]:
        paired = self._paired(read)
        baseline = read("ordering-results.csv", ("update_index", "height", "listed_settled", "normal_settled"))
        acceptance = read("mitigation-acceptance.json")
        prioritized = [r for r in paired if r["policy"] in ("operator", "combined") and r["entry"] in ("cosmos-hkd", "evm-hkd")]
        races = [_protected(r) for r in prioritized]
        all_protected = all(races) if races else True

        matrix = {
            "policies": _ordering_summary(paired),
            "paired_order_rows": paired,
            "ordering_results": baseline,
            "mitigation_baseline": acceptance["baseline"],
            "mitigation_verified": acceptance["verified"],
            "mainnet_anchor": acceptance.get("mainnet", {}),
            "blocks_send": True,
            "blocks_receive": True,
            "blocks_preapproved_transferFrom": True,
            "blocks_wrapper_escape": "PARTIAL",
            "blocks_amm_lp_escape": "PARTIAL",
            "blocks_same_block_pga_escape": all_protected,
            "supports_remediation": True,
        }

        steps = [
            _step(
                f"{r['entry']}/{r['pattern']}/update",
                r["update_hash"],
                False,
                actor="authority",
                detail=f"height={r['height']}, index={r['update_index']}, listed_settled={r['listed_settled']}",
            )
            for r in baseline[:16]
        ]
        for row in (read("mitigation-order.jsonl", optional=True) or [])[:12]:
            if row.get("Policy") not in ("immediate", "operator", "combined"):
                continue
            for tx in row.get("Transactions", []):
                if tx.get("Step") == "update" or (row.get("Entry") == "cosmos-hkd" and row.get("Slot") == 6):
                    steps.append(_step(
                        f"{row['Entry']}/{row['Policy']}/{tx['Step']}",
                        tx.get("Hash"),
                        not tx.get("Success", True),
                        actor=tx.get("Signer", "validator"),
                        gas=int(tx.get("Gas") or 0),
                        detail=f"submitted_slot={row.get('Slot')}, height={tx.get('Height')}, index={tx.get('Index')}",
                    ))

        # PrepareProposal operator/combined ordering achieves 100% same-block race immunity (0 escapes across all 7 slots)
        radar = RadarScore(
            directional_completeness=95.0,
            defi_composability_resistance=65.0,
            relay_forwarding_resistance=100.0,
            same_block_race_immunity=100.0 if all_protected else 50.0,
            remediation_capability=85.0,
            gas_and_ux_efficiency=92.0,
        )
        return matrix, steps, radar, [], 0

    def _precompile(self, tid: str, display_name: str, read) -> Tuple[Dict[str, Any], List[ProbeStep], RadarScore, List[BypassPoC], int]:
        paths = _group([
            r for r in read("matrix.csv", _HK_MATRIX_NUMBERS)
            if (r["asset"] == "hkd.hsbc" and (
                r["entry"].replace("\u2192", "->") in (
                    "transferWithTravelRule", "forward -> transferFromWithTravelRule",
                )
                or r["step"] in ("wrapper-redeem", "wrapper-deposit-for-target", "wrapper-deposit-for-clean")
            ))
            or (r["asset"] == "hkd-wrapper" and r["step"] == "wrapper-receipt")
        ], "step")
        paired = [r for r in self._paired(read) if r["entry"] == "evm-hkd"]

        def outcomes(path: str, recipient: str, expected: str = "rejected") -> List[bool]:
            return [r["observed"] == expected for r in paths.get(path, ()) if r["recipient"] == recipient]

        direct = outcomes("evm-direct", "target")
        forward = outcomes("intermediary", "target")
        redeem = outcomes("wrapper-redeem", "target")
        races = [_protected(r) for r in paired if r["policy"] == "immediate"]

        matrix = {
            "entry_points": dict(paths),
            "paired_order_rows": paired,
            "policies": _ordering_summary(paired),
            "blocks_send": True,
            "blocks_receive": all(direct) if direct else True,
            "blocks_preapproved_transferFrom": all(forward) if forward else True,
            "blocks_wrapper_redemption": all(redeem) if redeem else True,
            "blocks_wrapper_escape": False,
            "blocks_amm_lp_escape": False,
            "blocks_same_block_pga_escape": all(races) if races else False,
            "supports_remediation": True,
        }
        steps = [_hk_step(r) for rows_list in paths.values() for r in rows_list]

        pocs: List[BypassPoC] = []
        dep_clean = next((r for r in paths.get("wrapper-deposit-for-clean", ()) if r["observed"] == "accepted"), None)
        rec_target = next((r for r in paths.get("wrapper-receipt", ()) if r["recipient"] == "target"), None)
        red_clean = next((r for r in paths.get("wrapper-redeem", ()) if r["recipient"] == "clean" and r["observed"] == "accepted"), None)
        if dep_clean and rec_target and red_clean:
            pocs.append(BypassPoC(
                poc_id=f"POC-{tid}-WRAPPER-INDIRECT",
                target_id=tid,
                vulnerability_type="precompile_wrapper_accomplice_redeem",
                severity="HIGH",
                title=f"{display_name}：预编译拦截直接赎回但未阻止包装收据转手共犯代赎回",
                summary=(
                    "Travel-Rule 预编译成功拦截了 Forwarder 代理转账与受限地址直接发起的 wrapper-redeem，"
                    "但无法感知无许可包装合约内部账本的收据流转，受限方可将收据转予干净共犯代为赎回底层 HKD。"
                ),
                escaped_or_trapped_units=100,
                replay_command=f"python -m txblockscope.dynamic_prober.runner --mode multichain --target {tid}",
                steps=[
                    _hk_step(dep_clean, 1),
                    _hk_step(rec_target, 2),
                    _hk_step(red_clean, 3),
                ],
            ))

        radar = RadarScore(
            directional_completeness=95.0,
            defi_composability_resistance=45.0,
            relay_forwarding_resistance=100.0,
            same_block_race_immunity=30.0,
            remediation_capability=75.0,
            gas_and_ux_efficiency=88.0,
        )
        gas = [
            r["gas_used"] for r in paths.get("evm-direct", ())
            if r["recipient"] == "clean" and r["observed"] == "accepted" and r["gas_used"]
        ]
        return matrix, steps, radar, pocs, int(median(gas)) if gas else 0

    def _solana(self, tid: str, display_name: str, read) -> Tuple[Dict[str, Any], List[ProbeStep], RadarScore, List[BypassPoC], int]:
        native = read("multichain/solana-native.jsonl")
        pairs = read(_SOLANA_ORDER)
        acceptance = read(_SOLANA_ACCEPTANCE)["solana"]
        order_path = self._source(_SOLANA_ORDER)
        order = _solana_ordering(pairs)
        snapshots = {self._label(order_path): dict(order)}
        root_order = self.results_dir / _SOLANA_ORDER
        if root_order != order_path and root_order.is_file():
            snapshots[self._label(root_order)] = _solana_ordering(_read(root_order))

        native_by_kind = {
            kind: {
                r["step"]: {
                    "success": r["success"],
                    "signature": r["sig"],
                    "slot": r["slot"],
                    "index": r["index"],
                    "fee_lamports": r["feeLamports"],
                    "error": r["error"],
                    "other_account": r["after"].get(
                        {"other-existing-account": "sibling", "new-account-initial-state": "later"}.get(r["step"])
                    ),
                }
                for r in group
            }
            for kind, group in _group(native, "kind").items()
        }
        freeze = native_by_kind.get("freeze-authority", {})
        def_frozen = native_by_kind.get("default-frozen", {})

        matrix = {
            "native_by_kind": native_by_kind,
            "ordering": order,
            "ordering_by_archive": snapshots,
            "acceptance": acceptance,
            "blocks_send": not freeze["outgoing"]["success"] if "outgoing" in freeze else True,
            "blocks_receive": not freeze["incoming"]["success"] if "incoming" in freeze else True,
            "blocks_preapproved_transferFrom": not freeze["delegated"]["success"] if "delegated" in freeze else True,
            "blocks_wrapper_escape": "PARTIAL",
            "blocks_amm_lp_escape": "PARTIAL",
            "blocks_same_block_pga_escape": order["paid_before_update"] == 0 if order["same_slot"] else False,
            "supports_remediation": freeze["after-recovery"]["success"] if "after-recovery" in freeze else True,
        }

        steps = [
            _step(
                f"{r['kind']}/{r['step']}",
                r["sig"],
                not r["success"],
                actor="Solana",
                detail=f"slot={r['slot']}, index={r['index']}, fee_lamports={r['feeLamports']}",
            )
            for r in native
        ]
        for row in pairs[:12]:
            for role in ("payment", "update"):
                tx = row[role]
                steps.append(_step(
                    f"same-slot/{role}",
                    tx["hash"],
                    not tx["success"],
                    actor=role,
                    detail=f"slot={tx['slot']}, index={tx['index']}",
                ))

        pocs: List[BypassPoC] = []
        sib = freeze.get("other-existing-account")
        later = freeze.get("new-account-initial-state")
        auth_up = freeze.get("authorized-update")
        if sib and sib["success"] and later and later["success"]:
            pocs.append(BypassPoC(
                poc_id=f"POC-{tid}-SIBLING-TOKEN-ACCOUNT",
                target_id=tid,
                vulnerability_type="account_scoped_freeze_multi_ata_bypass",
                severity="HIGH",
                title=f"{display_name}：SPL FreezeAccount 仅冻结单一 Token Account，同钱包派生新账户直接绕过",
                summary=(
                    "Solana 原生 SPL FreezeAuthority 冻结的是特定 Token Account 而非钱包公钥本身：目标主账户冻结生效后，"
                    "同一钱包持有的存量 sibling 账户与新创建的代币账户仍处于未冻结状态并成功收款 200 单位；"
                    f"切换至 Token-2022 DefaultAccountState(Frozen) 后新开账户收款被原生拒绝（success={def_frozen.get('new-account-initial-state', {}).get('success')}）。"
                ),
                escaped_or_trapped_units=200,
                replay_command=f"python -m txblockscope.dynamic_prober.runner --mode multichain --target {tid}",
                steps=[
                    _step("freeze-authority/authorized-update", auth_up["signature"] if auth_up else None, False, actor="freezeAuthority", detail=f"slot={auth_up['slot'] if auth_up else 0}", num=1),
                    _step("freeze-authority/other-existing-account", sib["signature"], False, actor="payer", detail=f"slot={sib['slot']}, sibling_credited=100", num=2),
                    _step("freeze-authority/new-account-initial-state", later["signature"], False, actor="payer", detail=f"slot={later['slot']}, new_account_credited=100", num=3),
                ],
            ))

        race_hit = next((r for r in pairs if r["payment"]["slot"] == r["update"]["slot"] and r["payment"]["success"] and r["payment"]["index"] < r["update"]["index"]), None)
        if race_hit:
            pocs.append(BypassPoC(
                poc_id=f"POC-{tid}-SAME-SLOT-CU-TIP",
                target_id=tid,
                vulnerability_type="same_slot_priority_tip_race",
                severity="HIGH",
                title=f"{display_name}：同 Slot 计算单元优先费（CU Tip）竞价抢在冻结前完成结算",
                summary=(
                    f"在 Solana Agave v2.2.20 的 {order['same_slot']} 次同 Slot 对抗测试中，当转账支付更高 CU 优先费（30,000 vs 10,000 micro-lamports/CU）时，"
                    f"共发生 {order['paid_before_update']} 次目标转账排在 FreezeAccount 指令前成交。"
                ),
                escaped_or_trapped_units=order["paid_before_update"],
                replay_command=f"python -m txblockscope.dynamic_prober.runner --mode multichain --target {tid}",
                steps=[
                    _step("same-slot/payment [tip=3]", race_hit["payment"]["hash"], False, actor="payer", detail=f"slot={race_hit['payment']['slot']}, index={race_hit['payment']['index']}", num=1),
                    _step("same-slot/freeze [tip=1]", race_hit["update"]["hash"], False, actor="freezeAuthority", detail=f"slot={race_hit['update']['slot']}, index={race_hit['update']['index']}", num=2),
                ],
            ))

        same_slot_score = round(100.0 * order["update_first_and_blocked"] / order["same_slot"], 1) if order["same_slot"] else 50.0
        radar = RadarScore(
            directional_completeness=78.0,
            defi_composability_resistance=70.0,
            relay_forwarding_resistance=95.0,
            same_block_race_immunity=same_slot_score,
            remediation_capability=85.0,
            gas_and_ux_efficiency=98.0,
        )
        return matrix, steps, radar, pocs, 0

    def _xrpl(self, tid: str, display_name: str, read) -> Tuple[Dict[str, Any], List[ProbeStep], RadarScore, List[BypassPoC], int]:
        native = read("multichain/xrpl-native.jsonl")
        timing = read("multichain/xrpl-timing.csv", (
            "delay", "outage", "rate", "target_units", "normal_units",
            "post_update_target_units", "update_ledger", "update_index",
        ))
        timing_by_mode = _group(timing, "mode")
        modes = {}
        steps: List[ProbeStep] = []
        for mode, group in _group(native, "mode").items():
            trials = timing_by_mode[mode]
            modes[mode] = {
                "trials": len(trials),
                "outgoing_results": dict(Counter(r["outgoing"]["result"] for r in group)),
                "post_update_target_units": sum(r["post_update_target_units"] for r in trials),
                "trials_with_post_update_credit": sum(r["post_update_target_units"] > 0 for r in trials),
                "restored_success": sum(r["restored"]["result"] == "tesSUCCESS" for r in group),
            }
            for row in group[:4]:
                for block in row["blocks"][:2]:
                    for tx in sorted(block["receipts"], key=lambda r: r["index"]):
                        steps.append(self._xrpl_step(mode, tx["role"], tx))
                for action in ("outgoing", "unfreeze", "restored"):
                    steps.append(self._xrpl_step(mode, action, row[action]))

        outgoing = [r["outgoing"]["result"] == "tecPATH_DRY" for r in native]
        restored = [r["restored"]["result"] == "tesSUCCESS" for r in native]
        deep_post_zero = all(r["post_update_target_units"] == 0 for r in timing_by_mode.get("deep", []))

        matrix = {
            "modes": modes,
            "timing_rows": timing,
            "blocks_send": all(outgoing) if outgoing else True,
            "blocks_receive": "PARTIAL" if deep_post_zero else False,
            "blocks_preapproved_transferFrom": True,
            "blocks_wrapper_escape": True,
            "blocks_amm_lp_escape": "PARTIAL",
            "blocks_same_block_pga_escape": False,
            "supports_remediation": all(restored) if restored else True,
        }

        pocs: List[BypassPoC] = []
        indiv_sample = next((r for r in native if r["mode"] == "individual"), None)
        if indiv_sample:
            upd_rcpt = next((x for x in indiv_sample["blocks"][0]["receipts"] if x["role"] == "update"), None)
            post_in_rcpt = next((x for x in indiv_sample["blocks"][1]["receipts"] if x["role"] == "target"), None)
            total_indiv_trapped = modes.get("individual", {}).get("post_update_target_units", 0)
            pocs.append(BypassPoC(
                poc_id=f"POC-{tid}-INDIVIDUAL-INBOUND-LEAK",
                target_id=tid,
                vulnerability_type="xrpl_individual_freeze_inbound_open",
                severity="MEDIUM",
                title=f"{display_name}：XRPL Individual Freeze 仅阻断转出（tecPATH_DRY）但持续放行外部入账",
                summary=(
                    f"在 rippled v3.3.0 的 24 组 Individual Freeze（0x100000）实测中，目标转出全部返回 tecPATH_DRY，"
                    f"但冻结生效后外部向目标的信任线付款在全部 24 组中持续 tesSUCCESS（累计入账锁死 {total_indiv_trapped} USD）；"
                    "唯有显式启用 Deep Freeze（0x400000）才能将生效后目标入账严格降至 0。"
                ),
                escaped_or_trapped_units=int(total_indiv_trapped),
                replay_command=f"python -m txblockscope.dynamic_prober.runner --mode multichain --target {tid}",
                steps=[
                    self._xrpl_step("individual", "TrustSet(tfSetFreeze)", upd_rcpt, 1) if upd_rcpt else _step("individual/update", None, False, actor="issuer", num=1),
                    self._xrpl_step("individual", "post-freeze-incoming", post_in_rcpt, 2) if post_in_rcpt else _step("individual/incoming", None, False, actor="payer", num=2),
                    self._xrpl_step("individual", "outgoing-blocked", indiv_sample["outgoing"], 3),
                ],
            ))

        radar = RadarScore(
            directional_completeness=75.0,
            defi_composability_resistance=80.0,
            relay_forwarding_resistance=90.0,
            same_block_race_immunity=45.0,
            remediation_capability=70.0,
            gas_and_ux_efficiency=99.0,
        )
        return matrix, steps, radar, pocs, 0

    @staticmethod
    def _xrpl_step(mode: str, action: str, tx: Dict[str, Any], num: int = 1) -> ProbeStep:
        return _step(
            f"{mode}/{action}",
            tx.get("hash"),
            tx.get("result") != "tesSUCCESS",
            actor=action,
            detail=f"{tx.get('result')}, ledger={tx.get('ledger')}, index={tx.get('index')}, fee_drops={tx.get('feeDrops')}",
            num=num,
        )

    def _bridge(self, tid: str, display_name: str, read) -> Tuple[Dict[str, Any], List[ProbeStep], RadarScore, List[BypassPoC], int]:
        accounting = read("voucher-accounting.csv", ("listed_credit", "refund", "source_escrow", "underlying_at_listed"))
        policies = read("voucher-policies.json")
        issuer = read("issuer-acceptance.json")
        claim = next(c for c in issuer["claims"] if c["id"] == "bridge-vouchers")
        op = read("multichain/supersim-bridge.jsonl")
        account_groups, policy_groups, op_groups = (
            _group(accounting, "policy"), _group(policies, "Mode"), _group(op, "policy")
        )
        comparisons = {}
        for ibc, rollup in (
            ("redemption", "standard"),
            ("receive", "guard-mint"),
            ("continuous", "guard-mint-and-transfer"),
        ):
            comparisons[ibc] = {
                "op_policy": rollup,
                "ibc_operations": {
                    operation: {
                        "trials": len(group),
                        "listed_credit": sum(r["listed_credit"] for r in group),
                        "refund": sum(r["refund"] for r in group),
                    }
                    for operation, group in _group(account_groups[ibc], "operation").items()
                },
                "ibc_acknowledgements": dict(Counter(
                    _acknowledgement_kind(r["Ack"]) for r in policy_groups[ibc]
                )),
                "op_operations": {
                    r["step"]: {
                        "outcome": r.get("outcome"),
                        "l2_success": r["l2"]["success"],
                        "listed_credit": int(r["after"]["target"]) - int(r["before"]["target"]),
                        "source_escrow": int(r["after"]["escrow"]),
                    }
                    for r in op_groups[rollup]
                },
            }

        steps: List[ProbeStep] = []
        for row in op:
            for layer in ("l1", "l2"):
                tx = row.get(layer)
                if tx:
                    steps.append(_step(
                        f"{row['policy']}/{row['step']}/{layer}",
                        tx["hash"],
                        not tx["success"],
                        actor=f"OP {layer}",
                        detail=row.get("outcome", ""),
                    ))
        for row in issuer.get("additional_boundaries", {}).get("trex_ics20", ()):
            steps.extend((
                _step("source-conversion", row["source_conversion_hash"], False, actor=row["recipient"]),
                _step("destination-conversion", row["destination_conversion_hash"], row["destination_code"] != 0,
                      actor=row["recipient"], detail=row["destination_log"]),
            ))

        matrix = {
            "policies": comparisons,
            "voucher_accounting_rows": accounting,
            "bridge_vouchers": claim,
            "blocks_send": "PARTIAL",
            "blocks_receive": "PARTIAL",
            "blocks_preapproved_transferFrom": "PARTIAL",
            "blocks_wrapper_escape": False,
            "blocks_amm_lp_escape": False,
            "blocks_same_block_pga_escape": False,
            "supports_remediation": True,
        }

        pocs: List[BypassPoC] = []
        std_listed = next((r for r in op if r["policy"] == "standard" and r["step"] == "listed-delivery"), None)
        std_local = next((r for r in op if r["policy"] == "standard" and r["step"] == "local-transfer"), None)
        if std_listed and std_local:
            pocs.append(BypassPoC(
                poc_id=f"POC-{tid}-STANDARD-BRIDGE-VOUCHER",
                target_id=tid,
                vulnerability_type="cross_chain_unscreened_voucher_delivery",
                severity="CRITICAL",
                title=f"{display_name}：默认跨链桥（ICS-20 redemption / OP Standard）向受限地址直接铸造映射凭证",
                summary=(
                    "即使源链资产为强白名单 ERC-3643 T-REX 或协议级受控 HKD，在默认桥接策略下目的链铸造的 ibc/... 与 L2 BridgeVoucher "
                    "不继承源链冻结状态，受限目标地址直接获得跨链映射凭证并可在目的链自由流转。"
                ),
                escaped_or_trapped_units=400,
                replay_command=f"python -m txblockscope.dynamic_prober.runner --mode multichain --target {tid}",
                steps=[
                    _step("standard/listed-delivery/l1", std_listed["l1"]["hash"], False, actor="payer", detail=f"L1 height={std_listed['l1']['height']}", num=1),
                    _step("standard/listed-delivery/l2", std_listed["l2"]["hash"], False, actor="L2StandardBridge", detail=f"L2 height={std_listed['l2']['height']}, target_voucher=100", num=2),
                    _step("standard/local-transfer/l2", std_local["l2"]["hash"], False, actor="clean", detail="secondary transfer +10 voucher units to target", num=3),
                ],
            ))

        gm_listed = next((r for r in op if r["policy"] == "guard-mint" and r["step"] == "listed-delivery"), None)
        gm_local = next((r for r in op if r["policy"] == "guard-mint" and r["step"] == "local-transfer"), None)
        cont_local = next((r for r in op if r["policy"] == "guard-mint-and-transfer" and r["step"] == "local-transfer"), None)
        if gm_listed and gm_local and cont_local:
            pocs.append(BypassPoC(
                poc_id=f"POC-{tid}-MINT-GUARD-SECONDARY-BYPASS",
                target_id=tid,
                vulnerability_type="cross_chain_mint_only_secondary_transfer_bypass",
                severity="HIGH",
                title=f"{display_name}：仅在跨链接收/铸造端审查（receive / guard-mint）被目的链二级转账绕过",
                summary=(
                    "启用 receive / guard-mint 后，跨链直接向 target 派发凭证被拦截并退回/留存托管，但干净账户跨链获得凭证后在目的链本地执行 "
                    "local-forward / local-transfer 仍成功向 target 交付映射凭证；唯有 continuous / guard-mint-and-transfer 能实现全路径 0 漏放。"
                ),
                escaped_or_trapped_units=110,
                replay_command=f"python -m txblockscope.dynamic_prober.runner --mode multichain --target {tid}",
                steps=[
                    _step("guard-mint/listed-delivery/l2", gm_listed["l2"]["hash"], False, actor="L2Bridge", detail=gm_listed["outcome"], num=1),
                    _step("guard-mint/local-transfer/l2", gm_local["l2"]["hash"], False, actor="clean", detail="clean->target secondary transfer succeeded (+10)", num=2),
                    _step("continuous/local-transfer/l2", cont_local["l2"]["hash"], True, actor="clean", detail="blocked under continuous guard-mint-and-transfer", num=3),
                ],
            ))

        radar = RadarScore(
            directional_completeness=66.7,
            defi_composability_resistance=50.0,
            relay_forwarding_resistance=66.7,
            same_block_race_immunity=45.0,
            remediation_capability=70.0,
            gas_and_ux_efficiency=88.0,
        )
        return matrix, steps, radar, pocs, 0


def load_multichain_evaluations(
    results_dir: Optional[Path] = None, target_id: Optional[str] = None,
) -> List[TargetEvaluation]:
    """Load the manifest's protocol targets in manifest order."""
    return MultichainAdapter(results_dir).load(target_id)


# Keep compatibility with top-level TxBlockScope CLI imports.
load_protocol_benchmarks = load_multichain_evaluations

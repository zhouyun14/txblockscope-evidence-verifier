"""Unified schemas and scoring rubric for TxBlockScope."""
from __future__ import annotations

from dataclasses import asdict, dataclass, field
from typing import Any, Dict, List, Optional


BLOCKING_LAYERS = {
    "L0_ADMISSION": "L0 传播与准入层 (Mempool / CheckTx / Builder)",
    "L1_ORDERING": "L1 共识块内排序层 (Proposer Ordering / PGA)",
    "L2_PROTOCOL": "L2 协议原生资产层 (Native Freeze / Precompile)",
    "L3_CONTRACT": "L3 智能合约标准层 (ERC-20 Blacklist / ERC-3643 Whitelist)",
    "CROSS_CHAIN": "跨链桥与映射凭证层 (IBC / Rollup Standard Bridge)",
}


@dataclass
class EntryCoverage:
    """Static or dynamic blocking coverage on a specific token entry point."""
    function: str
    checks_msg_sender: bool = False
    checks_from: bool = False
    checks_to: bool = False
    uses_tx_origin: bool = False
    checks_when_not_paused: bool = False
    checks_identity_whitelist: bool = False
    checks_contract_receiver: bool = False
    notes: str = ""


@dataclass
class StaticScanReport:
    target_id: str
    name: str
    layer: str
    paradigm: str  # unidirectional_blacklist | bidirectional_blacklist | whitelist_registry | pause_only | hook_guarded | none
    source_origin: str  # verified_mainnet | solidity_source | bytecode_abi
    blacklist_vars: List[str] = field(default_factory=list)
    whitelist_vars: List[str] = field(default_factory=list)
    pause_vars: List[str] = field(default_factory=list)
    admin_freeze_fns: List[str] = field(default_factory=list)
    admin_unfreeze_fns: List[str] = field(default_factory=list)
    remediation_fns: List[str] = field(default_factory=list)  # destroyBlackFunds, wipeFrozenAddress, forcedTransfer
    entry_coverage: List[EntryCoverage] = field(default_factory=list)
    static_alerts: List[Dict[str, str]] = field(default_factory=list)

    def to_dict(self) -> Dict[str, Any]:
        return asdict(self)


@dataclass
class ProbeStep:
    step: int
    actor: str
    action: str
    tx_hash: Optional[str]
    reverted: bool
    gas_used: int
    detail: str


@dataclass
class BypassPoC:
    poc_id: str
    target_id: str
    vulnerability_type: str
    severity: str  # CRITICAL | HIGH | MEDIUM | LOW
    title: str
    summary: str
    escaped_or_trapped_units: int
    replay_command: str
    steps: List[ProbeStep] = field(default_factory=list)

    def to_dict(self) -> Dict[str, Any]:
        return asdict(self)


@dataclass
class RadarScore:
    """Six-dimensional 0..100 quantitative blocking completeness & cost-efficiency score."""
    directional_completeness: float      # 1. 收/发/代扣/授权全向拦截完备度
    defi_composability_resistance: float # 2. Wrapper / AMM LP 衍生品绕过抗性
    relay_forwarding_resistance: float   # 3. 合约代理转发 / tx.origin 绕过抗性
    same_block_race_immunity: float      # 4. 同块抢跑与排序竞争免疫度
    remediation_capability: float        # 5. 冻结后资金清退/追回与误伤恢复能力
    gas_and_ux_efficiency: float         # 6. 正常交易低开销与可用性表现

    @property
    def overall(self) -> float:
        weights = (0.25, 0.22, 0.13, 0.18, 0.10, 0.12)
        vals = (
            self.directional_completeness,
            self.defi_composability_resistance,
            self.relay_forwarding_resistance,
            self.same_block_race_immunity,
            self.remediation_capability,
            self.gas_and_ux_efficiency,
        )
        return round(sum(w * v for w, v in zip(weights, vals)), 1)

    def to_dict(self) -> Dict[str, Any]:
        d = asdict(self)
        d["overall"] = self.overall
        return d


@dataclass
class TargetEvaluation:
    target_id: str
    display_name: str
    chain_env: str
    layer: str
    paradigm: str
    static_report: Optional[Dict[str, Any]]
    dynamic_matrix: Dict[str, Any]
    radar_score: Dict[str, Any]
    pocs: List[Dict[str, Any]] = field(default_factory=list)
    normal_transfer_gas: int = 0

    def to_dict(self) -> Dict[str, Any]:
        return asdict(self)

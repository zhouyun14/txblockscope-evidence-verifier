# TxBlockScope

**Full-Stack Transfer-Control Analysis, Mainnet Freeze Forensics, and Pre-Release Verification Toolkit**

> **Author:** Zhou Yun · Hong Kong University of Science and Technology (MSBD5017 Individual Final Project)

TxBlockScope helps stablecoin issuers, RWA token developers, bridge teams, and compliance reviewers verify whether transfer restrictions (freezes, blacklists, allowlists, and voucher guards) actually take effect across five execution locations: **L0 Admission & Gateway**, **L1 Consensus Block Ordering**, **L2 Base-Chain Runtime**, **L3 Smart Contracts**, and **Cross-Chain Bridges**.

---

## Repository Layout

```text
.
├── txblockscope/                        # Core TxBlockScope Python + Solidity + Node.js toolkit
│   ├── __main__.py                      # Unified CLI entrypoint (`python -m txblockscope ...`)
│   ├── schema.py                        # Normalized cross-layer evidence schema
│   ├── audit.py                         # Report & bundle integrity + negative tamper checks
│   ├── static_analyzer/
│   │   └── scanner.py                   # AST / inheritance / modifier role-flow scanner
│   ├── dynamic_prober/
│   │   ├── anvil_prober.mjs             # Snapshot-isolated EVM prober (Anvil or embedded EVM)
│   │   ├── runner.py                    # Dynamic probe orchestrator
│   │   └── multichain_adapter.py        # Normalized adapter for hkchain, Solana, XRPL & bridges
│   ├── forensics/
│   │   ├── collector.py                 # Ethereum Mainnet eth_getLogs freeze collector
│   │   ├── analyzer.py                  # Pre-freeze outflow & post-freeze inflow analyzer
│   │   └── data/                        # Archived 192-event Mainnet dataset + SHA-256 manifest
│   ├── corpus/
│   │   ├── manifest.json                # 17 benchmark targets (11 EVM + 6 protocol/bridge)
│   │   ├── contracts/
│   │   │   ├── BenchmarkTokens.sol      # PaxosStylePYUSD, PaxGoldStyleRWA, vABUSD, vORIG, mPAUSE, cgUSD
│   │   │   └── AttackPrimitives.sol     # Open wrapper pool, minimal AMM pool, pull relay
│   │   └── mainnet_verified/            # Verified Mainnet Solidity sources (USDT, USDC, PYUSD, PAXG)
│   ├── reporting/                       # Interactive HTML dashboard & report generators
│   └── tests/
│       └── test_txblockscope.py         # Unit tests for scanner, schema, and forensics
├── TrexSanctionsModule.sol              # ERC-3643 freshness-aware sanctions compliance module
├── Experiment.sol                       # Course HKD (CHKD) freshness-gated ERC-20 benchmark
├── multichain/Fixtures.sol              # Plain ERC-20 baseline control contract
├── verify_evidence.py                   # Standalone zero-dependency offline evidence verifier
├── test_verify_evidence.py              # 8 unit tests for the offline verifier & tamper checks
└── data/                                # Pinned CSV/JSON evidence datasets & SHA-256 manifest
```

*Note: Proprietary baseline `hkchain` node sources are retained separately; all derived CSV/JSON/JSONL accounting artifacts required to independently verify the published numbers are included in `data/` and `txblockscope/forensics/data/`.*

---

## Prerequisites

- **Python 3.10+** (standard library is sufficient for the offline verifier, static scanner, forensics analyzer, and unit tests).
- **Optional (for full live EVM contract probing):** Node.js 18+ (`npm install ethers solc`) and/or Foundry (`anvil`).

---

## Quickstart: Verify & Run Tests

### 1. Standalone Offline Evidence Verifier (Zero Dependencies)

Recomputes all 8 evidence groups (admission flip, 56 paired ordering layouts, 9-block outage fallback, issuer retry reconciliation, IBC & OP bridge accounting, 192 Mainnet freeze summaries, and 17-target benchmark counts) and checks SHA-256 digests:

```bash
python -B verify_evidence.py
python -B -m unittest test_verify_evidence.py -v
```

### 2. Run `TxBlockScope` Static Scanner & Core Unit Tests

Run the static Solidity role-check scanner offline across all 11 EVM contracts in the manifest (`USDT`, `USDC`, `PYUSD`, `PAXG`, `ERC-3643`, `CHKD`, `cgUSD`, `vABUSD`, `vORIG`, `mPAUSE`, `PlainERC20`):

```bash
python -B -c "from txblockscope.static_analyzer.scanner import scan_all_manifest_targets; print([(r.target_id, r.paradigm, [a['code'] for a in r.static_alerts]) for r in scan_all_manifest_targets()])"
```

Run the `TxBlockScope` unit test suite (verifies static analyzer coverage, 192-event Mainnet dataset reconciliation, and tamper controls):

```bash
python -B -m unittest discover -s txblockscope/tests -v
```

### 3. Verify Archived Ethereum Mainnet Freeze Dataset (192 Events)

Re-analyze the pinned Mainnet freeze logs (`USDT`, `USDC`, `PYUSD`) and verify dataset SHA-256 integrity offline (pass `--refresh` only if you want to query live Mainnet RPCs):

```bash
python -B -m txblockscope forensics
```

### 4. Full Dynamic EVM Probing & End-to-End Audit (Optional Node.js Environment)

With Node.js (`npm install ethers solc @tokenysolutions/t-rex`) installed in your workspace, you can probe arbitrary custom Solidity contracts or run the full static + dynamic + forensics pipeline:

```bash
python -B -m txblockscope analyze --sol txblockscope/corpus/contracts/BenchmarkTokens.sol --contract AllowanceBypassToken
python -B -m txblockscope run-all
python -B -m txblockscope audit
```

---

## Key Smart Contracts Included

| Contract (`txblockscope/corpus/contracts/`) | Role in Benchmark |
| :--- | :--- |
| `ContractGuardCompliantToken` (`cgUSD`) | Custom receiver-guarded token blocking unapproved smart-contract pools (`to.code.length > 0`) while keeping EOA transfers permissionless |
| `AllowanceBypassToken` (`vABUSD`) | Synthetic control omitting `!blacklisted[from]` in `transferFrom` |
| `OriginOnlyBlacklistToken` (`vORIG`) | Synthetic control checking `tx.origin` instead of `from` and omitting recipient checks |
| `PaxosStylePYUSD` / `PaxGoldStyleRWA` | Local mechanism benchmarks for bidirectional freeze, fee-on-transfer, and wipe |
| `PermissionlessERC20Wrapper` & `MinimalConstantProductAMM` | Open-pool fixtures with independent share ledgers (`deposit`, `transfer`, `withdraw`, `addLiquidity`, `removeLiquidity`) |
| `ContractPullRelay` | Delegated pull relay testing `msg.sender` / `tx.origin` mismatches |

---

## License

MIT License — academic research and compliance verification prototype (HKUST MSBD5017).

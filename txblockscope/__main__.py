"""Unified CLI entrypoint for TxBlockScope."""
from __future__ import annotations

import argparse
import csv
import json
import sys
from datetime import datetime
from pathlib import Path
from typing import Any, Dict, List

from .audit import audit_output_directory, verify_bundle_dict
from .reporting.html_dashboard import build_html_dashboard
from .reporting.pdf_report_zh import generate_chinese_pdf_report
from .reporting.pptx_builder_zh import generate_chinese_pptx

HERE = Path(__file__).resolve().parent
DEFAULT_OUT = HERE.parent / "results" / "runs" / "txblockscope-final"


def _to_dict(obj: Any) -> Dict[str, Any]:
    if isinstance(obj, dict):
        return obj
    if hasattr(obj, "to_dict"):
        return obj.to_dict()
    raise TypeError(f"Unsupported evaluation object: {type(obj)}")


def _write_summary_csv(targets: List[Dict[str, Any]], csv_path: Path) -> None:
    rows = []
    for t in targets:
        dm = t.get("dynamic_matrix") or {}
        rs = t.get("radar_score") or {}
        rows.append({
            "target_id": t.get("target_id"),
            "display_name": t.get("display_name"),
            "layer": t.get("layer"),
            "chain_env": t.get("chain_env"),
            "paradigm": t.get("paradigm"),
            "blocks_send": dm.get("blocks_send"),
            "blocks_receive": dm.get("blocks_receive"),
            "blocks_preapproved_transferFrom": dm.get("blocks_preapproved_transferFrom"),
            "blocks_wrapper_escape": dm.get("blocks_wrapper_escape"),
            "blocks_amm_lp_escape": dm.get("blocks_amm_lp_escape"),
            "blocks_same_block_pga_escape": dm.get("blocks_same_block_pga_escape"),
            "supports_remediation": dm.get("supports_remediation"),
            "normal_transfer_gas": t.get("normal_transfer_gas", 0),
            "poc_count": len(t.get("pocs") or []),
            "score_overall": rs.get("overall"),
        })
    if not rows:
        return
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        writer.writeheader()
        writer.writerows(rows)


def assemble_full_bundle(target_filter: str | None = None, include_multichain: bool = True) -> Dict[str, Any]:
    from .dynamic_prober.runner import run_corpus_evaluations
    from .dynamic_prober.multichain_adapter import load_protocol_benchmarks
    from .forensics.analyzer import load_or_analyze_forensics

    evm_evals = [_to_dict(e) for e in run_corpus_evaluations(target_id=target_filter)]
    proto_evals = []
    if include_multichain and not target_filter:
        proto_evals = [_to_dict(e) for e in load_protocol_benchmarks()]

    targets = evm_evals + proto_evals
    all_pocs = []
    for t in targets:
        for p in (t.get("pocs") or []):
            all_pocs.append(p)

    forensics = load_or_analyze_forensics()
    return {
        "tool": "TxBlockScope",
        "version": "1.0.0",
        "generated_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "targets": targets,
        "all_pocs": all_pocs,
        "forensics": forensics,
    }


def cmd_run_all(args: argparse.Namespace) -> int:
    out_dir = Path(args.output)
    out_dir.mkdir(parents=True, exist_ok=True)

    bundle = assemble_full_bundle()
    errs = verify_bundle_dict(bundle)
    if errs:
        print("Bundle verification errors:", json.dumps(errs, ensure_ascii=False, indent=2), file=sys.stderr)
        return 1

    bundle_path = out_dir / "txblockscope-bundle.json"
    bundle_path.write_text(json.dumps(bundle, ensure_ascii=False, indent=2), encoding="utf-8")
    _write_summary_csv(bundle["targets"], out_dir / "benchmark-matrix.csv")

    html_path = build_html_dashboard(bundle, out_dir / "txblockscope-report.html")
    pdf_path = generate_chinese_pdf_report(bundle, out_dir / "final-report-zh.pdf")
    pptx_path = generate_chinese_pptx(bundle, out_dir / "final-presentation-zh.pptx")

    audit_res = audit_output_directory(out_dir)
    (out_dir / "audit-certificate.json").write_text(json.dumps(audit_res, ensure_ascii=False, indent=2), encoding="utf-8")

    print(json.dumps({
        "ok": audit_res["ok"],
        "output_dir": str(out_dir),
        "targets": len(bundle["targets"]),
        "pocs": len(bundle["all_pocs"]),
        "forensics_events": bundle["forensics"].get("total_events", 0),
        "deliverables": {
            "html": str(html_path),
            "pdf": str(pdf_path),
            "pptx": str(pptx_path),
            "csv": str(out_dir / "benchmark-matrix.csv"),
            "audit": str(out_dir / "audit-certificate.json"),
        },
    }, ensure_ascii=False, indent=2))
    return 0 if audit_res["ok"] else 1


def cmd_analyze(args: argparse.Namespace) -> int:
    from .dynamic_prober.runner import analyze_custom_solidity, analyze_mainnet_fork

    out_dir = Path(args.output)
    out_dir.mkdir(parents=True, exist_ok=True)

    if args.sol:
        ev = _to_dict(analyze_custom_solidity(
            sol_path=args.sol,
            contract_name=args.contract,
            freeze_fn=args.freeze_fn,
        ))
    elif args.mainnet_address:
        ev = _to_dict(analyze_mainnet_fork(
            address=args.mainnet_address,
            fork_url=args.fork_url,
        ))
    else:
        print("Specify either --sol <file.sol> or --mainnet-address <0x...>", file=sys.stderr)
        return 2

    single_bundle = {
        "tool": "TxBlockScope",
        "version": "1.0.0",
        "generated_at": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        "targets": [ev],
        "all_pocs": ev.get("pocs") or [],
        "forensics": {},
    }
    json_out = out_dir / f"{ev['target_id']}-analysis.json"
    html_out = out_dir / f"{ev['target_id']}-report.html"
    json_out.write_text(json.dumps(single_bundle, ensure_ascii=False, indent=2), encoding="utf-8")
    build_html_dashboard(single_bundle, html_out)
    print(json.dumps({
        "ok": True,
        "target_id": ev["target_id"],
        "display_name": ev["display_name"],
        "paradigm": ev["paradigm"],
        "radar_score": ev["radar_score"],
        "poc_count": len(ev.get("pocs") or []),
        "json_report": str(json_out),
        "html_report": str(html_out),
    }, ensure_ascii=False, indent=2))
    return 0


def cmd_forensics(args: argparse.Namespace) -> int:
    if args.refresh:
        from .forensics.collector import collect_mainnet_dataset
        collect_mainnet_dataset()
    from .forensics.analyzer import load_or_analyze_forensics
    summary = load_or_analyze_forensics()
    print(json.dumps(summary, ensure_ascii=False, indent=2))
    return 0


def cmd_audit(args: argparse.Namespace) -> int:
    res = audit_output_directory(args.output)
    print(json.dumps(res, ensure_ascii=False, indent=2))
    return 0 if res["ok"] else 1


def main(argv: List[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="txblockscope", description="Full-stack blockchain transaction-blocking analyzer & bypass prober")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_all = sub.add_parser("run-all", help="Run full static + dynamic + multichain + forensics pipeline and build HTML/PDF/PPTX")
    p_all.add_argument("--output", default=str(DEFAULT_OUT), help="Output directory")
    p_all.set_defaults(func=cmd_run_all)

    p_scan = sub.add_parser("scan", help="Run corpus static + dynamic scan")
    p_scan.add_argument("--target", default=None, help="Optional single target id")
    p_scan.add_argument("--output", default=str(DEFAULT_OUT), help="Output directory")
    p_scan.set_defaults(func=lambda a: (
        print(json.dumps(assemble_full_bundle(target_filter=a.target, include_multichain=not bool(a.target)), ensure_ascii=False, indent=2)) or 0
    ))

    p_an = sub.add_parser("analyze", help="Analyze an arbitrary Solidity file or live Mainnet token address")
    p_an.add_argument("--sol", default=None, help="Path to custom Solidity (.sol) file")
    p_an.add_argument("--contract", default=None, help="Optional contract name inside .sol file")
    p_an.add_argument("--freeze-fn", default=None, help="Optional override for admin freeze function name")
    p_an.add_argument("--mainnet-address", default=None, help="Ethereum mainnet ERC-20 contract address for Anvil fork probing")
    p_an.add_argument("--fork-url", default="https://ethereum-rpc.publicnode.com", help="Mainnet RPC endpoint for Anvil fork")
    p_an.add_argument("--output", default=str(HERE.parent / "results" / "runs" / "txblockscope-custom"), help="Output directory")
    p_an.set_defaults(func=cmd_analyze)

    p_for = sub.add_parser("forensics", help="Inspect or refresh Mainnet 100+ real freeze forensics dataset")
    p_for.add_argument("--refresh", action="store_true", help="Re-fetch live logs from Ethereum Mainnet RPC")
    p_for.set_defaults(func=cmd_forensics)

    p_aud = sub.add_parser("audit", help="Run offline integrity and tamper-control audit on delivered outputs")
    p_aud.add_argument("--output", default=str(DEFAULT_OUT), help="Directory containing txblockscope-bundle.json and deliverables")
    p_aud.set_defaults(func=cmd_audit)

    parsed = parser.parse_args(argv)
    return parsed.func(parsed)


if __name__ == "__main__":
    raise SystemExit(main())

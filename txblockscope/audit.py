"""Independent offline verifier and tamper-control auditor for TxBlockScope deliverables."""
from __future__ import annotations

import copy
import hashlib
import json
from pathlib import Path
from typing import Any, Dict, List


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def verify_bundle_dict(bundle: Dict[str, Any]) -> List[str]:
    """Validates internal consistency, conservation invariants, PoC structure, and forensics counts."""
    errors: List[str] = []
    targets = bundle.get("targets")
    if not isinstance(targets, list) or len(targets) < 10:
        errors.append("targets list missing or incomplete (<10 targets)")
        return errors

    seen_ids = set()
    total_pocs_from_targets = 0
    for t in targets:
        tid = t.get("target_id")
        if not tid or tid in seen_ids:
            errors.append(f"duplicate or missing target_id: {tid}")
        seen_ids.add(tid)

        rs = t.get("radar_score") or {}
        for dim in (
            "directional_completeness",
            "defi_composability_resistance",
            "relay_forwarding_resistance",
            "same_block_race_immunity",
            "remediation_capability",
            "gas_and_ux_efficiency",
            "overall",
        ):
            val = rs.get(dim)
            if val is None or not (0.0 <= float(val) <= 100.0):
                errors.append(f"{tid}: invalid radar dimension {dim}={val}")

        # Verify weighted overall score formula within 0.2 rounding tolerance
        if all(k in rs for k in (
            "directional_completeness",
            "defi_composability_resistance",
            "relay_forwarding_resistance",
            "same_block_race_immunity",
            "remediation_capability",
            "gas_and_ux_efficiency",
            "overall",
        )):
            expected = round(
                0.25 * float(rs["directional_completeness"])
                + 0.22 * float(rs["defi_composability_resistance"])
                + 0.13 * float(rs["relay_forwarding_resistance"])
                + 0.18 * float(rs["same_block_race_immunity"])
                + 0.10 * float(rs["remediation_capability"])
                + 0.12 * float(rs["gas_and_ux_efficiency"]),
                1,
            )
            if abs(expected - float(rs["overall"])) > 0.25:
                errors.append(f"{tid}: radar overall mismatch got={rs['overall']} expected={expected}")

        for poc in (t.get("pocs") or []):
            total_pocs_from_targets += 1
            if not poc.get("poc_id") or not poc.get("steps"):
                errors.append(f"{tid}: malformed PoC {poc.get('poc_id')}")

    all_pocs = bundle.get("all_pocs") or []
    if len(all_pocs) != total_pocs_from_targets:
        errors.append(f"all_pocs count ({len(all_pocs)}) != sum of target pocs ({total_pocs_from_targets})")

    # Domain invariants on canonical benchmark mechanisms
    by_id = {t["target_id"]: t for t in targets}
    if "ethereum-usdt" in by_id:
        dm = by_id["ethereum-usdt"].get("dynamic_matrix") or {}
        if dm.get("blocks_send") is not True or dm.get("blocks_receive") is not False:
            errors.append("ethereum-usdt invariant violated: must block send and NOT block receive")
    if "circle-usdc-v2" in by_id:
        dm = by_id["circle-usdc-v2"].get("dynamic_matrix") or {}
        if dm.get("blocks_send") is not True or dm.get("blocks_receive") is not True:
            errors.append("circle-usdc-v2 invariant violated: must block both send and receive")
        if dm.get("blocks_wrapper_escape") is not False:
            errors.append("circle-usdc-v2 invariant violated: permissionless wrapper escape must succeed")
    if "erc3643-trex" in by_id:
        dm = by_id["erc3643-trex"].get("dynamic_matrix") or {}
        if dm.get("blocks_wrapper_escape") is not True:
            errors.append("erc3643-trex invariant violated: unverified wrapper must be blocked")

    forensics = bundle.get("forensics") or {}
    if forensics:
        if int(forensics.get("total_events", 0)) < 100:
            errors.append(f"forensics sample size < 100: {forensics.get('total_events')}")
        tok_sum = sum(int(r.get("events", 0)) for r in (forensics.get("by_token") or []))
        if tok_sum != int(forensics.get("total_events", 0)):
            errors.append(f"forensics token event sum ({tok_sum}) != total_events ({forensics.get('total_events')})")

    return errors


def run_negative_tamper_controls(bundle: Dict[str, Any]) -> List[Dict[str, Any]]:
    """Runs 4 synthetic tamper mutations in memory and asserts each is caught by verify_bundle_dict."""
    controls = []

    # Mutation 1: Corrupt radar score
    m1 = copy.deepcopy(bundle)
    m1["targets"][0]["radar_score"]["overall"] = 99.9
    e1 = verify_bundle_dict(m1)
    controls.append({"control": "tamper_radar_overall", "rejected": len(e1) > 0, "errors": e1})

    # Mutation 2: Drop a PoC from top-level list
    m2 = copy.deepcopy(bundle)
    if m2.get("all_pocs"):
        m2["all_pocs"].pop()
        e2 = verify_bundle_dict(m2)
        controls.append({"control": "drop_poc_record", "rejected": len(e2) > 0, "errors": e2})

    # Mutation 3: Flip USDT blocks_receive invariant
    if any(t["target_id"] == "ethereum-usdt" for t in bundle.get("targets", [])):
        m3 = copy.deepcopy(bundle)
        for t in m3["targets"]:
            if t["target_id"] == "ethereum-usdt":
                t["dynamic_matrix"]["blocks_receive"] = True
        e3 = verify_bundle_dict(m3)
        controls.append({"control": "flip_usdt_receive_invariant", "rejected": len(e3) > 0, "errors": e3})

    # Mutation 4: Mismatch forensics event totals
    if bundle.get("forensics"):
        m4 = copy.deepcopy(bundle)
        m4["forensics"]["total_events"] = int(m4["forensics"]["total_events"]) + 5
        e4 = verify_bundle_dict(m4)
        controls.append({"control": "tamper_forensics_count", "rejected": len(e4) > 0, "errors": e4})

    return controls


def audit_output_directory(out_dir: Path | str, forensics_data_dir: Path | str | None = None) -> Dict[str, Any]:
    out = Path(out_dir)
    bundle_path = out / "txblockscope-bundle.json"
    if not bundle_path.exists():
        return {"ok": False, "errors": [f"Missing bundle: {bundle_path}"]}

    bundle = json.loads(bundle_path.read_text(encoding="utf-8"))
    errors = verify_bundle_dict(bundle)

    # Check deliverables existence & non-empty sizes
    for req_file in ("txblockscope-report.html", "final-report-zh.pdf", "final-presentation-zh.pptx"):
        fp = out / req_file
        if not fp.exists() or fp.stat().st_size < 4096:
            errors.append(f"Deliverable missing or unexpectedly small: {fp}")

    # Verify forensics dataset SHA-256 manifest if present
    if forensics_data_dir is None:
        forensics_data_dir = Path(__file__).resolve().parent / "forensics" / "data"
    else:
        forensics_data_dir = Path(forensics_data_dir)

    sha_manifest = forensics_data_dir / "sha256_manifest.json"
    if sha_manifest.exists():
        manifest = json.loads(sha_manifest.read_text(encoding="utf-8"))
        files_map = manifest.get("files", manifest)
        for rel_name, exp_hash in files_map.items():
            if not isinstance(exp_hash, str) or len(exp_hash) != 64:
                continue
            target_fp = forensics_data_dir / Path(rel_name).name
            if not target_fp.exists():
                errors.append(f"Forensics datafile missing: {target_fp}")
            elif sha256_file(target_fp) != exp_hash:
                errors.append(f"SHA-256 mismatch on {target_fp.name}")

    controls = run_negative_tamper_controls(bundle) if not errors else []
    if any(not c["rejected"] for c in controls):
        errors.append("One or more negative tamper controls failed to trigger rejection")

    return {
        "ok": len(errors) == 0,
        "targets_audited": len(bundle.get("targets", [])),
        "pocs_audited": len(bundle.get("all_pocs", [])),
        "forensics_events_audited": (bundle.get("forensics") or {}).get("total_events", 0),
        "negative_controls": controls,
        "errors": errors,
    }

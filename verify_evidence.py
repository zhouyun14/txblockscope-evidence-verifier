"""Recalculate the archived TxBlockScope accounting without chain access."""
import argparse
import csv
import hashlib
import json
import sys
from collections import Counter
from decimal import Decimal
from pathlib import Path

FILES = {"admission.csv", "observations.json"}
POLICIES = ("immediate", "operator", "issuer", "combined")
EXPECTED = {
    "admission": [84, 336],
    "ordering": [84, 0, 168, 168, 0, 0, 566, 0, 525],
    "outage": [2500, 500, 500, 17, 3, 17, 285, 13, 3900],
    "retry": [1, 5, 1, 1, 1, 1],
    "bridge": [100, 100, 0, 0, 100, 100, 0, 0, 100, 100, 10, 100, 0, 10, 100, 0, 0, 100],
    "mainnet": [192, 9, 13, 445083846580168, 4885, 205608675801472, 0],
    "same_block": [26302175, 1, 188, 33005117139],
    "suite": [17, 49],
}


class MissingObservation(ValueError):
    pass


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique(rows, *fields):
    index = {tuple(row[f] for f in fields): row for row in rows}
    require(len(index) == len(rows), "duplicate observation ID for " + ", ".join(fields))
    return index


def observed(index, key):
    if key not in index:
        raise MissingObservation(f"missing observation {key!r}")
    return index[key]


def load(folder):
    manifest = json.loads((folder / "manifest.json").read_bytes())
    require(manifest["schema"] == 1 and manifest["files"].keys() == FILES, "invalid manifest")
    for name, expected in manifest["files"].items():
        require(hashlib.sha256((folder / name).read_bytes()).hexdigest() == expected,
                f"SHA-256 mismatch: {name}")
    data = json.loads((folder / "observations.json").read_bytes())
    require(data["schema"] == 1, "unsupported observation schema")
    with (folder / "admission.csv").open(encoding="utf-8", newline="") as stream:
        data["admission"] = list(csv.DictReader(stream))
    return manifest, data


def admission(data):
    rows = data["admission"]
    unique(rows, "scenario", "payment")
    if len(rows) < 336:
        raise MissingObservation("fewer than 336 payment records")
    require(set(r["result"] for r in rows) <= {"rejected", "accepted"}, "unknown settlement result")
    passed = [r for r in rows if int(r["precheck"]) == 0]
    require(len(passed) == len(rows), "expected admitted cohort")
    return {"flip": sum(r["result"] == "rejected" for r in passed), "attempts": len(rows)}


def ordering(data):
    index = unique(data["ordering"], "policy", "entry", "target_first", "slot")
    output = {}
    for policy in POLICIES:
        rows = [observed(index, (policy, entry, first, position))
                for entry in ("cosmos-hkd", "evm-hkd", "token", "trex")
                for first in ("True", "False") for position in range(7)]
        require(all(0 <= r["target_paid"] <= 3 and 0 <= r["normal_paid"] <= 3 and
                    r["wait_blocks_sum"] >= 0 for r in rows), "invalid batch accounting")
        output[policy] = {"batches": len(rows), "attempts_per_group": len(rows) * 3, **{
            f: sum(r[f] for r in rows) for f in ("target_paid", "normal_paid", "wait_blocks_sum")}}
    require(len(index) == 56 * len(POLICIES), "unexpected extra batches")
    return output


def outage(data):
    records = unique(data["outage"], "policy")
    output = {}
    for policy, caps in (("keep", [0, 0]), ("pause3", [0, 0]), ("adaptive", [300, 300])):
        row = observed(records, (policy,))
        require(row["unit"] == "HKD base unit" and row["caps"] == caps, "wrong outage units or caps")
        payments = row["payments"]
        unique(payments, "ID")
        ages = Counter(p["Age"] for p in payments)
        if len(payments) < 34:
            raise MissingObservation("incomplete outage payment records")
        require(ages == {i: 6 if 4 <= i <= 7 else 2 for i in range(1, 10)}, "wrong outage load")
        require(all(p["Amount"] > 0 and p["Wait"] >= 0 and p["To"] in ("clean", "target")
                    for p in payments), "invalid outage payment")
        clean = [p for p in payments if p["To"] == "clean"]
        target = [p for p in payments if p["To"] == "target"]
        require(len(clean) == len(target) == 17, "invalid cohort sizes")
        paid_clean = [p for p in clean if p["Final"] in ("pay", "budget", "released")]
        queued = [p for p in paid_clean if p["Decision"] == "hold"]
        credited = sum(p["Amount"] for p in target if p["Final"] in ("pay", "budget", "released"))
        total_wait = sum(p["Wait"] for p in paid_clean)
        require(row["net_target"] == credited and row["net_clean"] == sum(p["Amount"] for p in paid_clean),
                "outage payment outcomes disagree with balance deltas")
        require(row["custody"][-1] == 0 and min(row["custody"]) >= 0, "outage custody does not close")
        peak = max(row["custody"])
        summary = row["summary"]
        require([credited, len(paid_clean), len(clean), total_wait, peak] ==
                [summary[f] for f in ("target_amount", "normal_paid", "normal_attempts",
                                     "normal_wait_sum", "peak_held")], "outage summary mismatch")
        output[policy] = {"payment_blocks": len(ages), "target_amount": credited,
                          "normal_attempts": len(clean), "normal_paid": len(paid_clean),
                          "queued_paid": len(queued), "normal_wait_sum": total_wait, "peak_held": peak,
                          "fees_ahkc": summary["fees_ahkc"],
                          "mean_wait_all_clean_paid": ratio(total_wait, len(paid_clean)),
                          "mean_wait_queued_clean_paid": ratio(sum(p["Wait"] for p in queued), len(queued))}
    return output


def ratio(numerator, denominator):
    return str(round(Decimal(numerator) / denominator, 2)) if denominator else None


def retry(data):
    rows = unique(data["retry"], "policy")
    output = {}
    for policy in ("once", "fixed", "reconcile"):
        row = observed(rows, (policy,))
        require(0 <= row["applied"] <= row["submissions"] and row["submissions"] > 0
                and row["fee_ahkc"] >= 0, "invalid retry accounting")
        output[policy] = {**row, "extra_submissions": row["submissions"] - 1}
    require(output["reconcile"]["status"] == "confirmed", "reconciliation did not confirm")
    return output


def bridge(data):
    ibc = unique(data["bridge"]["IBC"], "policy", "route")
    op = unique(data["bridge"]["OP"], "policy", "route")
    output = {"IBC": {}, "OP": {}}
    for policy in ("redemption", "receive", "continuous"):
        inbound = observed(ibc, (policy, "direct-listed"))
        local = observed(ibc, (policy, "local-forward"))
        require(inbound["listed_credit"] + inbound["refund"] == 100 and
                inbound["underlying_at_listed"] == local["underlying_at_listed"] == 0,
                "IBC direct delivery/refund or underlying mismatch")
        require(0 <= local["listed_credit"] <= 100 and local["refund"] == 0, "invalid IBC local outcome")
        output["IBC"][policy] = {"inbound": inbound["listed_credit"], "forward": local["listed_credit"],
                                 "inbound_attempt_units": 100, "forward_attempt_units": 100,
                                 "refund": inbound["refund"]}
    for policy in ("standard", "guard-mint", "guard-mint-and-transfer"):
        inbound = observed(op, (policy, "listed-delivery"))
        local = observed(op, (policy, "local-transfer"))
        require(-inbound["payer_delta"] == inbound["escrow_delta"] == 100 and
                inbound["supply_delta"] == inbound["target_delta"], "OP source/destination accounting mismatch")
        require(local["escrow_delta"] == local["supply_delta"] == local["payer_delta"] == 0 and
                0 <= local["target_delta"] <= 10, "invalid OP local accounting")
        if inbound["target_delta"] == 0:
            require(inbound["outcome"] == "relay-failed-escrow-retained", "OP failure disposition mismatch")
        output["OP"][policy] = {"inbound": inbound["target_delta"], "forward": local["target_delta"],
                                "inbound_attempt_units": 100, "forward_attempt_units": 10,
                                "escrow_delta": inbound["escrow_delta"]}
    return output


def mainnet(data):
    rows = unique(data["cohort"], "token")
    cohort = [observed(rows, (token,)) for token in ("USDT", "USDC", "PYUSD")]
    totals = {k: sum(row[k] for row in cohort) for k in (
        "events", "pre_20_block_out_events", "pre_20_block_out_tx_count", "pre_out_raw",
        "post_freeze_in_tx_count", "post_freeze_in_amount_raw", "same_block_out_tx_count")}
    return {"cohort": cohort, "totals": totals}


def same_block(data):
    case = data["case"]
    require(case["payment_index"] < case["update_index"] and case["amount_raw"] > 0,
            "same-block chronology mismatch")
    return case


def suite(data):
    rows = data["suite"]
    if len(rows) < 17:
        raise MissingObservation("incomplete benchmark manifest")
    return {"objects": len(rows), "cases": sum(r["case_count"] for r in rows),
            "evm_objects": sum(r["layer"] == "L3_CONTRACT" for r in rows)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data", type=Path, default=Path(__file__).resolve().parent / "data")
    args = parser.parse_args()
    try:
        manifest, data = load(args.data)
        result = verify(manifest, data)
    except (OSError, ValueError, TypeError, KeyError, ArithmeticError) as error:
        result = {"status": "NOT OBSERVED" if isinstance(error, FileNotFoundError) else "FAIL",
                  "error": str(error)}
    print(json.dumps(result, indent=2))
    return 0 if result["status"] == "PASS" else 1


def verify(manifest, data):
    checks = [
        (admission, ("admission",), "payment attempts", lambda r: list(r.values())),
        (ordering, ("ordering",), "payments; blocks", lambda r: [
            r["immediate"]["target_paid"], r["operator"]["target_paid"], r["immediate"]["normal_paid"],
            r["operator"]["normal_paid"], r["operator"]["wait_blocks_sum"], r["issuer"]["target_paid"],
            r["issuer"]["wait_blocks_sum"], r["combined"]["target_paid"], r["combined"]["wait_blocks_sum"]]),
        (outage, ("outage", "outage_summary"), "HKD base units; payments; blocks", lambda r: [
            r[p]["target_amount"] for p in ("keep", "pause3", "adaptive")] + [
            r[p]["normal_paid"] for p in ("keep", "pause3", "adaptive")] + [
            r["adaptive"][k] for k in ("normal_wait_sum", "queued_paid", "peak_held")]),
        (retry, ("retry",), "submissions; effective updates; ahkc", lambda r: [
            r[p][k] for k in ("submissions", "applied") for p in ("once", "fixed", "reconcile")]),
        (bridge, ("ibc", "op"), "per-route voucher or underlying base units", lambda r: [
            r["IBC"][p][k] for p in ("redemption", "receive", "continuous") for k in ("inbound", "forward", "refund")]
            + [r["OP"][p][k] for p in ("standard", "guard-mint", "guard-mint-and-transfer")
               for k in ("inbound", "forward", "escrow_delta")]),
        (mainnet, ("cohort",), "freeze events; transactions; millionths of nominal USD",
         lambda r: list(r["totals"].values())),
        (same_block, ("case",), "one matched receipt pair; USDC base units",
         lambda r: [r[k] for k in ("block", "payment_index", "update_index", "amount_raw")]),
        (suite, ("suite",), "benchmark objects and case records", lambda r: [r["objects"], r["cases"]]),
    ]
    outcome = {}
    for function, sources, units, project in checks:
        name = function.__name__
        entry = {"unit": units, "sources": [manifest["sources"][s] for s in sources]}
        try:
            entry["metrics"] = function(data)
            require(project(entry["metrics"]) == EXPECTED[name], "differs from pinned report checkpoint")
            entry["status"] = "PASS"
        except MissingObservation as error:
            entry.update(status="NOT OBSERVED", error=str(error))
        except (ValueError, KeyError, TypeError, IndexError, ArithmeticError) as error:
            entry.update(status="FAIL", error=str(error))
        outcome[name] = entry
    status = ("FAIL" if any(row["status"] == "FAIL" for row in outcome.values()) else
              "NOT OBSERVED" if any(row["status"] == "NOT OBSERVED" for row in outcome.values()) else "PASS")
    return {"schema": 1, "status": status, "checks": outcome}


if __name__ == "__main__":
    sys.exit(main())

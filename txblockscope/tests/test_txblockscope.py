"""Offline acceptance tests for the TxBlockScope corpus and final deliverables."""

import hashlib
import json
import posixpath
import re
import shutil
import subprocess
import unittest
import xml.etree.ElementTree as ET
from collections import Counter
from html.parser import HTMLParser
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch
from zipfile import ZipFile

from txblockscope.audit import audit_output_directory
from txblockscope.forensics.analyzer import load_or_analyze_forensics, verify_mainnet_dataset
from txblockscope.static_analyzer.scanner import scan_all_manifest_targets


ROOT = Path(__file__).resolve().parents[2]
DATA_DIR = ROOT / "txblockscope" / "forensics" / "data"
FINAL_DIR = ROOT / "results" / "runs" / "txblockscope-final"
DATASET = "mainnet_freeze_dataset.json"
SUMMARY = "forensics_summary.json"
MANIFEST = "sha256_manifest.json"

TARGET_IDS = (
    "ethereum-usdt", "circle-usdc-v2", "paypal-pyusd", "paxos-paxg", "erc3643-trex",
    "course-chkd", "contract-guard-usd", "allowance-bypass-usd", "origin-flawed-token",
    "pause-only-token", "plain-erc20-baseline",
)
EVENT_COUNTS = {"USDT": 93, "USDC": 63, "PYUSD": 36}


def read_json(path):
    return json.loads(path.read_bytes())


class StaticAnalyzerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.reports = scan_all_manifest_targets()
        cls.by_id = {report.target_id: report for report in cls.reports}

    def entry(self, report, name):
        matches = [entry for entry in report.entry_coverage if entry.function == name]
        self.assertEqual(len(matches), 1, f"{report.target_id} must report {name} exactly once")
        return matches[0]

    def test_all_eleven_manifest_contracts(self):
        self.assertEqual(len(self.reports), 11)
        self.assertCountEqual([report.target_id for report in self.reports], TARGET_IDS)
        for report in self.reports:
            with self.subTest(target=report.target_id):
                self.assertEqual(report.layer, "L3_CONTRACT")
                self.assertTrue(report.entry_coverage)

    def test_usdt_screens_debited_accounts_but_not_recipients(self):
        report = self.by_id["ethereum-usdt"]
        self.assertEqual(report.source_origin, "verified_mainnet")
        self.assertEqual(report.paradigm, "unidirectional_blacklist")
        self.assertIn("isBlackListed", report.blacklist_vars)
        self.assertIn("destroyBlackFunds", report.remediation_fns)
        transfer = self.entry(report, "transfer")
        delegated = self.entry(report, "transferFrom")
        self.assertIs(transfer.checks_msg_sender, True)
        self.assertIs(transfer.checks_to, False)
        self.assertIs(delegated.checks_from, True)
        self.assertIs(delegated.checks_to, False)
        self.assertIn("UNIDIRECTIONAL_NO_RECIPIENT_CHECK", {a["code"] for a in report.static_alerts})

    def test_usdc_screens_both_transfer_directions(self):
        report = self.by_id["circle-usdc-v2"]
        self.assertEqual(report.source_origin, "verified_mainnet")
        self.assertEqual(report.paradigm, "bidirectional_blacklist")
        transfer = self.entry(report, "transfer")
        delegated = self.entry(report, "transferFrom")
        self.assertIs(transfer.checks_msg_sender, True)
        self.assertIs(transfer.checks_to, True)
        self.assertIs(delegated.checks_from, True)
        self.assertIs(delegated.checks_to, True)

    def test_course_token_screens_recipient_and_list_freshness(self):
        report = self.by_id["course-chkd"]
        self.assertIn("blocked", report.blacklist_vars)
        self.assertIn("addBlocked", report.admin_freeze_fns)
        for name in ("transfer", "transferFrom"):
            with self.subTest(entry=name):
                entry = self.entry(report, name)
                self.assertIs(entry.checks_to, True)
                self.assertIs(entry.checks_from, False)
                self.assertIs(entry.checks_msg_sender, False)
                self.assertIn("maxConfirmationAge", entry.notes)
        self.assertIn("TRANSFER_FROM_MISSING_OWNER_CHECK", {a["code"] for a in report.static_alerts})

    @unittest.skipUnless(
        (ROOT / "node_modules/@tokenysolutions/t-rex/contracts/token/Token.sol").is_file(),
        "Requires @tokenysolutions/t-rex package installed in node_modules",
    )
    def test_erc3643_recognizes_identity_registry_freeze_pause_and_recovery(self):
        report = self.by_id["erc3643-trex"]
        self.assertEqual(report.paradigm, "whitelist_registry")
        self.assertIn("_tokenIdentityRegistry", report.whitelist_vars)
        self.assertIn("setAddressFrozen", report.admin_freeze_fns)
        self.assertIn("forcedTransfer", report.remediation_fns)
        self.assertIn("recoveryAddress", report.remediation_fns)
        self.assertIs(self.entry(report, "transfer").checks_msg_sender, True)
        self.assertIs(self.entry(report, "transferFrom").checks_from, True)
        for name in ("transfer", "transferFrom"):
            with self.subTest(entry=name):
                entry = self.entry(report, name)
                self.assertIs(entry.checks_to, True)
                self.assertIs(entry.checks_identity_whitelist, True)
                self.assertIs(entry.checks_when_not_paused, True)
                self.assertIn("maxConfirmationAge", entry.notes)

    def test_plain_erc20_has_no_screening(self):
        report = self.by_id["plain-erc20-baseline"]
        self.assertEqual(report.paradigm, "none")
        self.assertFalse(report.blacklist_vars or report.whitelist_vars or report.pause_vars)
        self.assertIn("NO_SANCTIONS_CONTROLS", {a["code"] for a in report.static_alerts})

    def test_manifest_with_missing_source_reports_target(self):
        with TemporaryDirectory() as directory:
            manifest = Path(directory) / "manifest.json"
            manifest.write_text(json.dumps({"evm_targets": [{
                "id": "missing-contract", "name": "Missing contract", "source_file": "absent.sol",
            }]}), encoding="utf-8")
            with self.assertRaisesRegex(FileNotFoundError, r"No source file found.*missing-contract"):
                scan_all_manifest_targets(manifest)


class ForensicsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dataset = read_json(DATA_DIR / DATASET)
        cls.archived_summary = read_json(DATA_DIR / SUMMARY)

    def copy_evidence(self, directory):
        for name in (DATASET, SUMMARY, MANIFEST):
            shutil.copyfile(DATA_DIR / name, directory / name)

    def test_load_and_recompute_offline_from_local_evidence(self):
        with TemporaryDirectory() as temporary:
            directory = Path(temporary)
            self.copy_evidence(directory)
            with (
                patch("socket.getaddrinfo", side_effect=AssertionError("Offline test resolved a host")),
                patch("socket.socket.connect", side_effect=AssertionError("Offline test opened a connection")),
            ):
                cached = load_or_analyze_forensics()
                rebuilt = load_or_analyze_forensics(directory / DATASET, force_recompute=True)
            self.assertEqual(rebuilt, cached)
            self.assertEqual(rebuilt, read_json(directory / SUMMARY))
            self.assertEqual(rebuilt["total_events"], 192)
            self.assertIs(rebuilt["verification_ok"], True)
            self.assertEqual(rebuilt["metadata"]["network"], "ethereum-mainnet")
            self.assertEqual(rebuilt["metadata"]["chain_id"], 1)
            self.assertIs(rebuilt["collection_metadata"]["classic_usdc_case_verified"], True)
            self.assertEqual(verify_mainnet_dataset(self.dataset, directory / MANIFEST), [])

    def test_archived_sha256_manifest_matches_both_files(self):
        manifest = read_json(DATA_DIR / MANIFEST)
        self.assertEqual(manifest["algorithm"], "SHA-256")
        expected = {
            name: hashlib.sha256((DATA_DIR / name).read_bytes()).hexdigest()
            for name in (DATASET, SUMMARY)
        }
        self.assertEqual(manifest["files"], expected)
        self.assertEqual(self.archived_summary["dataset_sha256"], expected[DATASET])
        self.assertEqual(verify_mainnet_dataset(self.dataset), [])

    def test_token_counts_and_amounts_reconcile_with_raw_events(self):
        events = self.dataset["events"]
        summary = load_or_analyze_forensics()
        self.assertEqual(len(events), 192)
        self.assertEqual(self.dataset["total_events"], len(events))
        self.assertEqual(Counter(row["token"] for row in events), EVENT_COUNTS)
        self.assertEqual({row["token"]: row["events"] for row in summary["by_token"]}, EVENT_COUNTS)
        self.assertEqual(sum(row["events"] for row in summary["by_token"]), summary["total_events"])

        metrics = (
            (("pre_20_block_out", "same_block_out"), "escape_events", "escape_tx_count",
             "escape_transfer_count", "escape_amount_raw", "escape_usd"),
            (("post_freeze_in",), "post_freeze_in_events", "post_freeze_in_tx_count",
             "post_freeze_in_transfer_count", "post_freeze_in_amount_raw", "post_freeze_in_usd"),
            (("post_freeze_50k_in",), "post_freeze_50k_in_events", "post_freeze_50k_in_tx_count",
             "post_freeze_50k_in_transfer_count", "post_freeze_50k_in_amount_raw", "post_freeze_50k_in_usd"),
            (("destructions",), "remediated_events", None,
             "destroyed_count", "destroyed_amount_raw", "destroyed_usd"),
        )
        for stats in summary["by_token"]:
            cohort = [row for row in events if row["token"] == stats["token"]]
            for windows, affected_key, tx_key, log_key, raw_key, usd_key in metrics:
                with self.subTest(token=stats["token"], metric=raw_key):
                    # Use transaction hash and log index as the on-chain log identity.
                    logs = {(log["tx_hash"], log["log_index"]): log["amount_raw"]
                            for row in cohort for window in windows for log in row[window]}
                    self.assertEqual(stats[affected_key], sum(any(row[w] for w in windows) for row in cohort))
                    self.assertEqual(stats[log_key], len(logs))
                    if tx_key is not None:
                        self.assertEqual(stats[tx_key], len({tx_hash for tx_hash, _ in logs}))
                    self.assertEqual(stats[raw_key], sum(logs.values()))
                    self.assertAlmostEqual(stats[usd_key], sum(logs.values()) / 1_000_000, places=6)

        by_token = {row["token"]: row for row in summary["by_token"]}
        self.assertEqual(by_token["USDT"]["post_freeze_in_events"], 40)
        self.assertEqual(by_token["USDT"]["post_freeze_in_amount_raw"], 205_608_675_801_472)
        for token in ("USDC", "PYUSD"):
            with self.subTest(token=token):
                self.assertEqual(by_token[token]["post_freeze_in_events"], 0)
                self.assertEqual(by_token[token]["post_freeze_in_amount_raw"], 0)
        for total, per_token in (
            ("pre_or_same_block_escape_events", "escape_events"),
            ("pre_or_same_block_escape_tx_count", "escape_tx_count"),
            ("post_freeze_incoming_affected_events", "post_freeze_in_events"),
            ("post_freeze_incoming_total_tx_count", "post_freeze_in_tx_count"),
            ("post_freeze_50k_affected_events", "post_freeze_50k_in_events"),
            ("post_freeze_50k_tx_count", "post_freeze_50k_in_tx_count"),
            ("remediated_events", "remediated_events"),
        ):
            with self.subTest(total=total):
                self.assertEqual(summary[total], sum(row[per_token] for row in summary["by_token"]))
        for total, raw in (
            ("total_pre_or_same_block_escape_usd", "escape_amount_raw"),
            ("total_post_freeze_trapped_usd", "post_freeze_in_amount_raw"),
            ("total_post_freeze_50k_trapped_usd", "post_freeze_50k_in_amount_raw"),
            ("total_remediated_usd", "destroyed_amount_raw"),
        ):
            with self.subTest(total=total):
                expected = sum(row[raw] for row in summary["by_token"]) / 1_000_000
                self.assertAlmostEqual(summary[total], expected, places=6)

    def test_verify_rejects_in_memory_freeze_field_tamper(self):
        first, *remaining = self.dataset["events"]
        changed = {**first, "freeze_block": first["freeze_block"] + 1}
        errors = verify_mainnet_dataset({**self.dataset, "events": [changed, *remaining]})
        self.assertIn("events[0]: freeze fields differ from the census log", errors)
        self.assertIn(f"Supplied dataset differs from {DATASET} in the manifest", errors)

    def test_verify_rejects_changed_dataset_bytes(self):
        with TemporaryDirectory() as temporary:
            directory = Path(temporary)
            self.copy_evidence(directory)
            with (directory / DATASET).open("ab") as stream:
                stream.write(b"\n")
            self.assertTrue(read_json(directory / DATASET) == self.dataset)
            self.assertEqual(verify_mainnet_dataset(self.dataset, directory / MANIFEST), [
                f"SHA-256 mismatch on {DATASET}",
            ])

    def test_loader_rejects_tampered_cached_summary(self):
        with TemporaryDirectory() as temporary:
            directory = Path(temporary)
            self.copy_evidence(directory)
            changed = {**self.archived_summary, "total_events": 193}
            (directory / SUMMARY).write_text(json.dumps(changed), encoding="utf-8")
            with self.assertRaisesRegex(ValueError, r"SHA-256 mismatch.*forensics_summary\.json"):
                load_or_analyze_forensics(directory / DATASET)


class AuditTests(unittest.TestCase):
    @unittest.skipUnless(FINAL_DIR.exists(), "Requires generated results/runs/txblockscope-final bundle")
    def test_final_directory_passes_with_four_specific_tamper_rejections(self):
        audit = audit_output_directory(FINAL_DIR)
        self.assertIs(audit["ok"], True, audit["errors"])
        self.assertEqual(audit["errors"], [])
        self.assertEqual(audit["forensics_events_audited"], 192)

        expected_errors = {
            "tamper_radar_overall": r"radar overall mismatch",
            "drop_poc_record": r"all_pocs count .* != sum of target pocs",
            "flip_usdt_receive_invariant": r"ethereum-usdt invariant violated",
            "tamper_forensics_count": r"forensics token event sum .* != total_events",
        }
        controls = audit["negative_controls"]
        self.assertCountEqual([control["control"] for control in controls], expected_errors.keys())
        for control in controls:
            with self.subTest(control=control["control"]):
                self.assertIs(control["rejected"], True)
                self.assertRegex("\n".join(control["errors"]), expected_errors[control["control"]])

    def test_empty_output_directory_reports_missing_bundle(self):
        with TemporaryDirectory() as directory:
            result = audit_output_directory(directory)
            self.assertIs(result["ok"], False)
            bundle = Path(directory) / "txblockscope-bundle.json"
            self.assertEqual(result["errors"], [f"Missing bundle: {bundle}"])


class InlineScripts(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=False)
        self.scripts = []
        self.current = None

    def handle_starttag(self, tag, attrs):
        if tag == "script":
            self.current = (dict(attrs), [])

    def handle_data(self, data):
        if self.current is not None:
            self.current[1].append(data)

    def handle_endtag(self, tag):
        if tag == "script" and self.current is not None:
            attrs, chunks = self.current
            if "src" not in attrs:
                self.scripts.append((attrs, "".join(chunks)))
            self.current = None


@unittest.skipUnless((FINAL_DIR / "txblockscope-report.html").exists(), "Requires generated HTML report bundle")
class HtmlReportTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.html = (FINAL_DIR / "txblockscope-report.html").read_text(encoding="utf-8")
        parser = InlineScripts()
        parser.feed(cls.html)
        parser.close()
        cls.scripts = parser.scripts

    def test_html_has_no_unresolved_templates_and_embeds_valid_bundle(self):
        placeholders = re.compile(
            r"\{\s*(?:payload_json|generated_at|html\.escape\(generated_at\))\s*\}"
            r"|(?<!\$)\{\{\s*[\w.]+\s*\}\}|\{%[^\n]*?%\}"
        )
        self.assertEqual(placeholders.findall(self.html), [])
        payloads = [source for attrs, source in self.scripts
                    if attrs.get("id") == "txblock-data" and attrs.get("type") == "application/json"]
        self.assertEqual(len(payloads), 1)
        expected = read_json(FINAL_DIR / "txblockscope-bundle.json")
        self.assertTrue(
            json.loads(payloads[0]) == expected, "Embedded report data differs from the final bundle"
        )

    def test_html_inline_javascript_passes_node_check(self):
        node = shutil.which("node")
        self.assertIsNotNone(node, "Node.js is required for the inline JavaScript syntax check")
        script_types = {"", "text/javascript", "application/javascript", "module"}
        scripts = [(attrs.get("type", ""), source) for attrs, source in self.scripts
                   if attrs.get("type", "") in script_types]
        self.assertTrue(scripts, "The HTML contains no inline JavaScript")
        for index, (kind, source) in enumerate(scripts, start=1):
            with self.subTest(script=index):
                self.assertTrue(source.strip(), "The inline script is empty")
                command = [node, "--check", "-"]
                if kind == "module":
                    command.insert(1, "--input-type=module")
                result = subprocess.run(
                    command, input=source.encode("utf-8"), capture_output=True, timeout=15
                )
                self.assertEqual(result.returncode, 0, result.stderr.decode("utf-8", errors="replace"))


@unittest.skipUnless((FINAL_DIR / "final-report-zh.pdf").exists(), "Requires generated PDF/PPTX deliverables")
class DocumentArtifactTests(unittest.TestCase):
    def test_pdf_has_header_pages_cross_reference_and_eof(self):
        pdf = (FINAL_DIR / "final-report-zh.pdf").read_bytes()
        self.assertGreater(len(pdf), 0)
        self.assertIsNotNone(re.match(rb"%PDF-\d\.\d\b", pdf), "Invalid PDF header")
        end = re.search(rb"startxref\s+(\d+)\s+%%EOF\s*\Z", pdf)
        self.assertIsNotNone(end, "The PDF trailer or EOF marker is missing")
        xref_offset = int(end.group(1))
        self.assertLess(xref_offset, end.start())
        xref = pdf[xref_offset:end.start()]
        self.assertIsNotNone(re.match(rb"xref\s+\d+\s+\d+", xref), "Invalid PDF cross-reference offset")
        self.assertIsNotNone(re.search(rb"trailer\s*<<.*?/Root\s+\d+\s+\d+\s+R", xref, re.S))
        self.assertIsNotNone(re.search(rb"/Type\s*/Page\b", pdf), "The report has no page object")

    def test_pptx_has_valid_zip_and_resolvable_slide_parts(self):
        path = FINAL_DIR / "final-presentation-zh.pptx"
        self.assertGreater(path.stat().st_size, 0)
        presentation_ns = "{http://schemas.openxmlformats.org/presentationml/2006/main}"
        relationship_ns = "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}"
        package_ns = "{http://schemas.openxmlformats.org/package/2006/relationships}"
        with ZipFile(path) as pptx:
            self.assertIsNone(pptx.testzip(), "A PPTX member failed its ZIP integrity check")
            self.assertEqual(ET.fromstring(pptx.read("[Content_Types].xml")).tag,
                             "{http://schemas.openxmlformats.org/package/2006/content-types}Types")
            presentation = ET.fromstring(pptx.read("ppt/presentation.xml"))
            self.assertEqual(presentation.tag, f"{presentation_ns}presentation")
            slides = presentation.findall(f"{presentation_ns}sldIdLst/{presentation_ns}sldId")
            self.assertTrue(slides, "The presentation has no slides")
            relationships = ET.fromstring(pptx.read("ppt/_rels/presentation.xml.rels"))
            slide_paths = {
                rel.attrib["Id"]: posixpath.normpath(posixpath.join("ppt", rel.attrib["Target"])).lstrip("/")
                for rel in relationships.findall(f"{package_ns}Relationship")
                if rel.attrib["Type"] == relationship_ns[1:-1] + "/slide"
            }
            for slide in slides:
                slide_id = slide.get(f"{relationship_ns}id")
                with self.subTest(slide=slide_id):
                    self.assertIn(slide_id, slide_paths)
                    slide_xml = ET.fromstring(pptx.read(slide_paths[slide_id]))
                    self.assertEqual(slide_xml.tag, f"{presentation_ns}sld")


if __name__ == "__main__":
    unittest.main()

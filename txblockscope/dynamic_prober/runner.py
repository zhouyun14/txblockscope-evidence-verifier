"""Run the Anvil dynamic prober and load archived protocol benchmarks."""
from __future__ import annotations

import argparse
import inspect
import json
import shutil
import subprocess
import sys
from dataclasses import asdict, fields, is_dataclass
from pathlib import Path
from typing import List, Optional

from ..schema import TargetEvaluation
from .multichain_adapter import load_multichain_evaluations

_HERE = Path(__file__).resolve().parent
_PACKAGE = _HERE.parent
_EVALUATION_FIELDS = {field.name for field in fields(TargetEvaluation)}


def _manifest():
    return json.loads((_PACKAGE / "corpus" / "manifest.json").read_text(encoding="utf-8-sig"))


def _flag(args, flag, value):
    if value is not None:
        args.extend((flag, str(value)))


def _scan(scanner, function_name, primary, context):
    function = getattr(scanner, function_name, None)
    if not callable(function):
        return None
    try:
        signature = inspect.signature(function)
        if not signature.parameters:
            return None
        first, *rest = signature.parameters.values()
        args = []
        kwargs = {}
        if first.kind == inspect.Parameter.KEYWORD_ONLY:
            kwargs[first.name] = primary
        else:
            args.append(primary)
        for parameter in rest:
            if parameter.kind == inspect.Parameter.POSITIONAL_ONLY and parameter.name in context:
                args.append(context[parameter.name])
            if parameter.kind in (inspect.Parameter.POSITIONAL_OR_KEYWORD, inspect.Parameter.KEYWORD_ONLY):
                if parameter.name in context:
                    kwargs[parameter.name] = context[parameter.name]
            if parameter.kind == inspect.Parameter.VAR_KEYWORD:
                kwargs.update({k: v for k, v in context.items() if k not in signature.parameters})
        report = function(*args, **kwargs)
        if hasattr(report, "to_dict"):
            report = report.to_dict()
        elif is_dataclass(report):
            report = asdict(report)
        return report if isinstance(report, dict) else None
    except Exception:
        # Static analysis is optional and must not discard dynamic evidence.
        return None


def _attach_static_reports(evaluations, *, source=None, contract=None, freeze_fn=None, address=None, fork_url=None):
    try:
        from ..static_analyzer import scanner
    except ImportError:
        return

    targets = _manifest()["evm_targets"]
    for evaluation in evaluations:
        if evaluation.static_report is not None:
            continue
        if address:
            target = next((t for t in targets if (t.get("mainnet_address") or "").lower() == address.lower()), {})
        else:
            target = next((t for t in targets if t["id"] == evaluation.target_id), {})
        origin = "verified_mainnet" if target.get("mainnet_address") else "solidity_source"
        context = {
            "target_id": evaluation.target_id,
            "name": evaluation.display_name,
            "display_name": evaluation.display_name,
            "layer": evaluation.layer,
            "paradigm": evaluation.paradigm,
            "contract_name": contract or target.get("contract_name"),
            "freeze_fn": freeze_fn or target.get("freeze_fn"),
            "source_origin": origin,
            "fork_url": fork_url,
        }
        context = {name: value for name, value in context.items() if value is not None}
        sources = [source] if source else [
            _PACKAGE / target[key] for key in ("source_file", "fallback_source_file") if target.get(key)
        ]
        for path in sources:
            if not path.is_file():
                continue
            file_context = dict(context)
            if target.get("fallback_source_file") and path == _PACKAGE / target["fallback_source_file"]:
                file_context["source_origin"] = "solidity_source"
            evaluation.static_report = _scan(scanner, "scan_file", path, file_context)
            if evaluation.static_report is None:
                try:
                    solidity = path.read_text(encoding="utf-8-sig")
                except (OSError, UnicodeError):
                    continue
                evaluation.static_report = _scan(scanner, "scan_solidity_source", solidity, file_context)
            if evaluation.static_report is not None:
                break
        if address and evaluation.static_report is None:
            for name in ("scan_mainnet_address", "scan_address"):
                evaluation.static_report = _scan(scanner, name, address, context)
                if evaluation.static_report is not None:
                    break


class DynamicProberRunner:
    """Python entry points for the sibling Node prober and local archives."""

    def __init__(
        self,
        node: Optional[str] = None,
        anvil_prober_path: Optional[Path] = None,
        results_dir: Optional[Path] = None,
    ):
        default_win_node = Path("C:/Program Files/nodejs/node.exe")
        self.node = node or shutil.which("node") or (str(default_win_node) if default_win_node.is_file() else "node")
        self.anvil_prober_path = Path(anvil_prober_path or _HERE / "anvil_prober.mjs").resolve()
        self.results_dir = results_dir

    def _run_anvil(self, args: List[str]) -> List[TargetEvaluation]:
        try:
            result = subprocess.run(
                [self.node, str(self.anvil_prober_path), *args],
                cwd=_PACKAGE.parent,
                capture_output=True,
                text=True,
                encoding="utf-8",
                check=True,
            )
        except FileNotFoundError as exc:
            raise RuntimeError(f"Node executable unavailable: {self.node}") from exc
        except subprocess.CalledProcessError as exc:
            if not self.anvil_prober_path.is_file():
                raise RuntimeError(f"Anvil prober script unavailable: {self.anvil_prober_path}") from None
            detail = (exc.stderr or "").strip()
            if "--fork-url" in args:
                fork_url = args[args.index("--fork-url") + 1]
                if fork_url:
                    detail = detail.replace(fork_url, "[RPC URL]")
            message = f"Anvil prober exited with status {exc.returncode}"
            raise RuntimeError(f"{message}: {detail}" if detail else message) from None
        try:
            payload = json.loads(result.stdout)
        except json.JSONDecodeError as exc:
            raise ValueError("Anvil prober stdout did not contain valid JSON") from exc
        if not isinstance(payload, dict) or not isinstance(payload.get("evaluations"), list):
            raise ValueError("Anvil prober JSON must contain an evaluations list")
        evaluations = []
        for index, evaluation in enumerate(payload["evaluations"]):
            if not isinstance(evaluation, dict):
                raise ValueError(f"Anvil evaluation #{index + 1} must be a JSON object")
            data = {key: value for key, value in evaluation.items() if key in _EVALUATION_FIELDS}
            data.setdefault("static_report", None)
            try:
                evaluations.append(TargetEvaluation(**data))
            except TypeError as exc:
                raise ValueError(f"Invalid Anvil evaluation #{index + 1}: {exc}") from exc
        return evaluations

    def probe_corpus(self, target_id: Optional[str] = None) -> List[TargetEvaluation]:
        args = ["--mode", "corpus"]
        _flag(args, "--target", target_id)
        evaluations = self._run_anvil(args)
        _attach_static_reports(evaluations)
        return evaluations

    def probe_custom_solidity(
        self,
        sol_path: Path | str,
        contract_name: Optional[str] = None,
        freeze_fn: Optional[str] = None,
    ) -> List[TargetEvaluation]:
        source = Path(sol_path).resolve()
        args = ["--mode", "custom-sol", "--sol", str(source)]
        _flag(args, "--contract", contract_name)
        _flag(args, "--freeze-fn", freeze_fn)
        evaluations = self._run_anvil(args)
        _attach_static_reports(evaluations, source=source, contract=contract_name, freeze_fn=freeze_fn)
        return evaluations

    def probe_mainnet_fork(
        self, address: str, fork_url: Optional[str] = None,
    ) -> List[TargetEvaluation]:
        args = ["--mode", "mainnet-fork", "--address", address]
        _flag(args, "--fork-url", fork_url)
        evaluations = self._run_anvil(args)
        _attach_static_reports(evaluations, address=address, fork_url=fork_url)
        return evaluations

    def probe_multichain(self, target_id: Optional[str] = None) -> List[TargetEvaluation]:
        return load_multichain_evaluations(self.results_dir, target_id)

    def run_full_benchmark(self, target_id: Optional[str] = None) -> List[TargetEvaluation]:
        if target_id is None:
            return self.probe_corpus() + self.probe_multichain()
        if any(t["id"] == target_id for t in _manifest()["protocol_benchmarks"]):
            return self.probe_multichain(target_id)
        return self.probe_corpus(target_id)


def probe_corpus(target_id: Optional[str] = None) -> List[TargetEvaluation]:
    return DynamicProberRunner().probe_corpus(target_id)


def probe_custom_solidity(
    sol_path: Path | str,
    contract_name: Optional[str] = None,
    freeze_fn: Optional[str] = None,
) -> List[TargetEvaluation]:
    return DynamicProberRunner().probe_custom_solidity(sol_path, contract_name, freeze_fn)


def probe_mainnet_fork(address: str, fork_url: Optional[str] = None) -> List[TargetEvaluation]:
    return DynamicProberRunner().probe_mainnet_fork(address, fork_url)


def run_full_benchmark(
    target_id: Optional[str] = None, results_dir: Optional[Path] = None,
) -> List[TargetEvaluation]:
    return DynamicProberRunner(results_dir=results_dir).run_full_benchmark(target_id)


# Keep the existing top-level TxBlockScope CLI's Python imports usable.
run_corpus_evaluations = probe_corpus


def _single(evaluations: List[TargetEvaluation]) -> TargetEvaluation:
    if len(evaluations) != 1:
        raise ValueError(f"Expected one Anvil evaluation, got {len(evaluations)}")
    return evaluations[0]


def analyze_custom_solidity(sol_path, contract_name=None, freeze_fn=None) -> TargetEvaluation:
    return _single(probe_custom_solidity(sol_path, contract_name, freeze_fn))


def analyze_mainnet_fork(address, fork_url=None) -> TargetEvaluation:
    return _single(probe_mainnet_fork(address, fork_url))


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mode", choices=("corpus", "custom-sol", "mainnet-fork", "multichain", "all"),
                        default="corpus")
    parser.add_argument("--target", help="Limit the benchmark to one manifest target ID")
    parser.add_argument("--sol", type=Path)
    parser.add_argument("--contract")
    parser.add_argument("--freeze-fn")
    parser.add_argument("--address")
    parser.add_argument("--fork-url")
    parser.add_argument("--output", type=Path, help="Write JSON to this file instead of stdout")
    args = parser.parse_args(argv)
    if args.mode == "custom-sol" and args.sol is None:
        parser.error("--mode custom-sol requires --sol")
    if args.mode == "mainnet-fork" and not args.address:
        parser.error("--mode mainnet-fork requires --address")

    runner = DynamicProberRunner()
    try:
        if args.mode == "custom-sol":
            evaluations = runner.probe_custom_solidity(args.sol, args.contract, args.freeze_fn)
        elif args.mode == "mainnet-fork":
            evaluations = runner.probe_mainnet_fork(args.address, args.fork_url)
        elif args.mode == "multichain":
            evaluations = runner.probe_multichain(args.target)
        elif args.mode == "all":
            evaluations = runner.run_full_benchmark(args.target)
        else:
            evaluations = runner.probe_corpus(args.target)
        output = json.dumps({"evaluations": [item.to_dict() for item in evaluations]}, indent=2) + "\n"
        if args.output is not None:
            args.output.write_text(output, encoding="utf-8")
        else:
            sys.stdout.write(output)
    except (OSError, RuntimeError, ValueError) as exc:
        print(f"{parser.prog}: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

"""Public entry points for TxBlockScope's Ethereum mainnet forensics."""

from importlib import import_module


__all__ = [
    "collect_mainnet_dataset",
    "verify_mainnet_dataset",
    "analyze_mainnet_dataset",
    "load_or_analyze_forensics",
]


def __getattr__(name: str):
    if name not in __all__:
        raise AttributeError(f"module {__name__!r} has no attribute {name!r}")
    module = ".collector" if name == "collect_mainnet_dataset" else ".analyzer"
    return getattr(import_module(module, __name__), name)

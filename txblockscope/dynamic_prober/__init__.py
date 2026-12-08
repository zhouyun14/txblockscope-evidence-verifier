"""Public entry points for TxBlockScope dynamic benchmarks."""
from importlib import import_module

from .multichain_adapter import MultichainAdapter, load_multichain_evaluations

__all__ = [
    "MultichainAdapter",
    "load_multichain_evaluations",
    "DynamicProberRunner",
    "probe_corpus",
    "probe_custom_solidity",
    "probe_mainnet_fork",
    "run_full_benchmark",
]


def __getattr__(name):
    # Defer importing the runner so python -m can execute it directly.
    if name in __all__:
        return getattr(import_module(".runner", __name__), name)
    raise AttributeError(f"module {__name__!r} has no attribute {name!r}")

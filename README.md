# TxBlockScope Evidence Verifier

MSBD5017 course project by Zhou Yun. This standalone offline program recomputes selected accounting results from the technical report.

## Verify in a clean directory

Use Python 3.10 or later. The verifier uses the standard library. Unpack this directory, open a terminal in it, and run:

```text
python -B verify_evidence.py
python -B -m unittest -v
```

The verifier prints JSON with eight check results, units, denominators where applicable, and source references. Exit status 0 requires every check to pass. A missing required observation yields `NOT OBSERVED`. Invalid digests, contradictory balances, and disagreement with the pinned report checkpoint yield `FAIL`. Use `--data PATH` to choose a directory with the same versioned format. The verifier makes no network requests and does not change its input files.

## Reproduction scope

The public repository contains the standalone evidence verifier, its tests, and selected derived datasets. The hkchain integration source and node environment are retained separately. Readers can reproduce the published accounting from the supplied evidence. Re-executing the hkchain integration experiments requires authorized access to that environment.

`data/admission.csv` contains observation IDs, test roles, precheck codes, and final outcomes. `data/observations.json` contains permitted accounting projections for the order, outage, retry and bridge experiments, benchmark counts, historical freeze summaries and one matched mainnet receipt pair. `data/manifest.json` identifies the original archive paths and hashes the two packaged inputs. File hashes measure consistency with that manifest. The historical figures are recomputed from archived summaries in this distribution. Independent full event collection and consensus execution are distinct workflows.

The normalized data uses fixture asset base units. Stablecoin history uses six-decimal raw amounts and nominal USD at one dollar per token. The 336 admission observations and the 168 target payments per ordering policy have different denominators. The OP bridge results use a separate local simulation from the IBC integration.

## Authorized integration environment

Use the existing authorized hkchain checkout and its course README for the runner. The recorded setup uses Go 1.23.8, Linux amd64 with gcc (or Linux Docker on Windows), Node/npm with the checked-in lockfile, and Python with ReportLab for historical report generation. The documented preparation builds the course Solidity fixtures with npm and the Go application with the pinned toolchain. The course mitigation runner provisions its own local fixtures and produces the native receipts and balance output consumed by the offline verifier. Use the checkout's course README for the exact build, local deployment, and integration test commands. Archived OP Supersim, Agave and standalone rippled have their own pinned environments under the multichain README.


# DAOS distributed transactions in TLA+

While studying DAOS, I found several DTX and MVCC bugs that were also documented in upstream pull requests. I added TLA+ regression checks for these cases. So far, I haven’t confirmed any additional bugs in the paths I reviewed at [DAOS a00e3a68c](https://github.com/daos-stack/daos/commit/a00e3a68c35bdcbc81c80ad43547a7e8f1da3db0).

I’m still learning how DAOS works, and I may have misunderstood parts of these workflows. I’ll revisit the models and conclusions as my understanding improves.

## Bugs covered by TLA+ regression checks

| Upstream PR | What went wrong | Model and TLC evidence |
|---|---|---|
| [#19819](https://github.com/daos-stack/daos/pull/19819) | A conditional update could miss a write after a punch in the same compound request when the existence check ignored minor epoch ordering. | [MVCC](MVCC.tla) · [Earlier predicate](mvcc/logs/master-all.log) violates `Conditional`. The [revised predicate](mvcc/logs/pr-all.log) passes across 3,375 distinct states. |
| [#19568](https://github.com/daos-stack/daos/pull/19568) · b28 backport of [#19567](https://github.com/daos-stack/daos/pull/19567) | After a participant restarted, it could accept a delayed ABORT from an excluded former leader. | [Failover](nasf/Failover.tla) · [Earlier sender policy](nasf/traces/Failover-pre19828.txt) violates `Agreement`. The [guarded model](audit/logs/nasf.txt) passes across 61,934 distinct states. |

These bounded checks cover the modeled behavior. I did not test the b28 backport separately.

## Verification summary

In the separate five-model review, all [63 TLC runs](review/results.md) matched their expected outcomes. Thirty checks completed without a violation. The other 33 generated expected traces that exercise specific branches or test assumptions.

| Model | Coverage |
|---|---|
| [Handoff](review/Handoff.tla) | Commit on Share, synchronous fallback and resync |
| [Pin](review/Pin.tla) | Ownership during abort, refresh and prepare |
| [Authority](review/Authority.tla) | Pool map changes, restart and readmission |
| [Resend](review/Resend.tla) | Epoch checks and membership updates on retry |
| [CpdCycle](review/CpdCycle.tla) | Read timestamps, cache eviction and replica votes |

The [model guide](review/README.md) explains the source paths, assumptions and limits of each check.

## Run the current review

Use Python 3.9+, Java 17 and [tla2tools.jar](https://github.com/tlaplus/tlaplus/releases). From the repository root, run the full suite or select a module. The runner uses `../daos/tla2tools.jar` by default and accepts an absolute path through `TLA2TOOLS_JAR`.

```sh
python3 -B review/run.py
python3 -B review/run.py CpdCycle
```

The full run regenerates the [results table](review/results.md). Each run prints a temporary directory containing all generated configurations and logs. The repository keeps [selected examples](review/examples) from the recorded review. TLC checks the specifications without compiling or starting DAOS. The runner verifies each expected outcome and stops on an unexpected result.

## Historical fixes and TLA+ checks

[Browse the comparison table](audit/bugfixes.md) · [Download the CSV](audit/bugfixes.csv)

The table links 117 historical PRs to model source, trace predicates and control results. It separates policy comparisons from related protocol tests and records each PR’s status at the audit date.

## Additional suites

Run `./verify.sh` for core checks or `python3 -B nasf/run.py` for historical variants. See [protocol notes](archive/protocol-f653f2b.md), [timelines](archive/diagrams.md), [MVCC](mvcc/README.md), [serializability](serial/README.md) and [source comparisons](audit/README.md) for details.

Patch snapshots and extracted behavior originate in [DAOS](https://github.com/daos-stack/daos/tree/a6900356a). The DAOS checkout and TLC jar are external dependencies.

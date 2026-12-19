# DAOS transaction audit

> Historical examples · [Current review](../README.md) · [TLC results](../review/results.md)

[Historical fixes and TLA+ checks](bugfixes.md) · [CSV by PR and case](bugfixes.csv)

Run `python3 audit/bugfixes.py` from the repository root to regenerate both tables from saved logs and audit records. The script works offline and leaves the model runs unchanged.

The [model mapping](model-map.csv) and [scenario notes](findings.csv) preserve the December 18, 2026 snapshot. The later [reviewed revision](https://github.com/daos-stack/daos/commit/a00e3a68c35bdcbc81c80ad43547a7e8f1da3db0) includes #19779.

## Additional checks

* [RestartPacking](RestartPacking.tla) follows two attempts through lookup, update, punch, conflict, cleanup and packing. The [11-state trace](logs/slot-local.log) ends with a stale count. The reset policy passes 16 states. A witness confirms the second attempt remains reachable. The modeled path follows [obj_tx.c](https://github.com/daos-stack/daos/blob/a6900356a/src/object/obj_tx.c) and [obj_rpc.c](https://github.com/daos-stack/daos/blob/a6900356a/src/object/obj_rpc.c). The test does not execute the wire codec.
* [CollectiveCheck](CollectiveCheck.tla) uses two members and one unrelated target beyond its aggregation watermark. The [older policy](logs/rank-local.log) can skip an all-missing result. The [newer policy](logs/rank-19779.log) checks both reply orders and retries on unknown membership. Placement, transport and repeated recovery rounds remain abstract. The two C versions of [dtx_merge_check_result](https://github.com/daos-stack/daos/blob/a6900356a/src/dtx/dtx_common.c) each agree with their own [TLA+ reducer](../CheckRules.tla) for 225 pairs, including unreachable combinations and substituted error codes.
* [BioReuse](BioReuse.tla) covers cancellation while asynchronous writes are outstanding, including an error during wait. [#19822](https://github.com/daos-stack/daos/pull/19822) and the [minor-epoch case](../mvcc/README.md) have other authors. Both are excluded from the Nasf-Fan counts.

Run `python3 -B audit/run.py` from the repository root. The runner works on temporary copies and reverses an already applied patch fragment before comparing versions. Only the reducer is compiled here. See the [11 checks](logs/new.txt), [core regressions](logs/core.txt), [MVCC runs](logs/mvcc.txt), [serializability checks](logs/serial.txt), [historical variants](logs/nasf.txt) and [current review](../README.md).

## Reproduction

The optional source probes require a DAOS checkout, Python 3.9+, Git and a C compiler. Set `DAOS_ROOT` if the checkout is outside `../daos`. The historical MVCC comparison expects a checkout before #19819. Run `python3 sanitize_logs.py` before publishing newly generated logs.

For local source indexes, run `python3 source_scan.py` and `python3 audit/tree.py`. Generated indexes are excluded from Git.

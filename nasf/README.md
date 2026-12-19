# Historical DTX regression suite

> Historical examples · [Current review](../README.md) · [TLC results](../review/results.md)

[Illustrated scenarios](../archive/diagrams.md) · [Historical fixes and checks](../audit/bugfixes.md)

| Model | Behavior under test |
|---|---|
| [Failover](Failover.tla) · [Diagram](../archive/diagrams.md#case-19567) | Reject delayed abort from an excluded leader after restart. Exercise stale maps and readmission. |
| [Wal](Wal.tla) · [Diagram](../archive/diagrams.md#case-19696) | Preserve prepare evidence, CoS state and ownership when WAL completion overlaps abort. |
| [Collective](Collective.tla) · [Diagram](../archive/diagrams.md#case-19745) | Distinguish missing, busy, aged and unrelated responses. See the [later reducer comparison](../audit/CollectiveCheck.tla). |
| [Maintenance](Maintenance.tla) · [Diagram](../archive/diagrams.md#case-17142) | Maintain counts, references and queue membership across reindex, aggregation and close. |
| [Boot](Boot.tla) · [Diagram](../archive/diagrams.md#case-19435) | Gate reads and rebuild on recovery. Coordinate election, DRAIN eligibility, retry and shutdown. |
| [Cpd](Cpd.tla) · [Diagram](../archive/diagrams.md#case-16535) | Recheck handles and transaction state across waits. [Slot reuse](../audit/RestartPacking.tla) is a separate test. |
| [Partial](Partial.tla) · [Diagram](../archive/diagrams.md#case-15335) | Retain partial commit evidence and prevent rollback. |
| [Replay](Replay.tla) · [Diagram](../archive/diagrams.md#case-9904) | Restore valid records and avoid duplicate cleanup. |
| [Dispatch](Dispatch.tla) · [Diagram](../archive/diagrams.md#case-3114) | Preserve RPC and callback accounting. |
| [Owner](Owner.tla) · [Diagram](../archive/diagrams.md#case-7967) | Check ownership, repeated execution and forwarding lifetimes. |

Run `python3 -B nasf/run.py` from the repository root. The first output line names the temporary directory. Ten default models and 49 fault variants must meet their expectations. Exit 12 denotes an expected invariant violation in the selected negative tests. Exit 13 covers the temporal failures selected by the runner. Inspect the [summary](../audit/logs/nasf.txt) and [saved traces](traces).

Two questions require system-level tests. Can an old RPC remain valid across exclusion and readmission? Can a worker that still holds a container reference outlive the resync shutdown protocol? The weakened models identify the assumptions that those experiments must test.

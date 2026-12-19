# Protocol models at f653f2b

> Historical examples · [Current review](../README.md) · [TLC results](../review/results.md)

The first run used [f653f2b80](https://github.com/daos-stack/daos/commit/f653f2b80fb4cdab4574c04a591dab0fc7051330), Java 17 and TLC 7c00e6c. The lexical scan found 166 candidate files and 952 functions. Macros, function pointers, test sources and unusual declarations can affect the count. These finite models were written by hand.

## Source correspondence

| DAOS source in the original checkout | Model behavior |
|---|---|
| obj_tx.c 2423–2466 and srv_obj.c 2848–2985 | Map change, DER_MISMATCH and ORF_RESEND. Local restarts with a new epoch after cleanup. Cluster also permits a same-epoch resend after failover. |
| dtx_common.c 1206–1404 and 2419 onward | LeaderEnd validates before handling errors. A ready decision takes priority. The original CHECK abstracts a single remote response. |
| dtx_rpc.c 847–980 | Remote commit, partial commit, retry and local commit. A timed-out ABORT can arrive after local completion. Epoch-zero corruption is separate. |
| dtx_resync.c 98–341 | Start, Check, CheckTimeout, Recheck, ResyncAbort and ResyncLocal. Recheck absence before claiming the abort path. Check redundancy group viability for prepared entries. |
| vos_dtx.c 2320–2550 and 2586–2699 | The version learned through CHECK and the entry version after membership update are separate. A pending recovery decision blocks resend. |
| dtx_srv.c 288–325 and dtx_rpc.c 199–225, 1176–1290 | Ask captures the request version. Reply and Apply occur separately. Recheck NONEXIST locally. Wait for PREPARED or INPROGRESS. Preserve uncertainty after aggregation and record orphan history. |
| vos_dtx.c 817–870, 1887–1959, 3126–3290 and 4356–4370 | Deferred abort, failed pin, commit exclusion, stale epochs, handle validation and reindex. |

## Reading the traces

[Cluster](../Cluster.tla) checks agreement, acknowledgment stability, monotonic decisions, orphan handling, partial evidence and the conditions for corruption. [Local](../Local.tla) checks ownership, release after prepare, epoch guards, CPD atomicity and acknowledgment validity.

The original [checkout trace](../results/checkout.log) has seven states. An abort arrives during a successful WAL operation. The guarded profile restores preparation evidence before release. [#19696](https://github.com/daos-stack/daos/pull/19696) addresses this ordering. The separate [pin race](../results/pinRace.log) assumes a concurrent authorized abort. [CoS allocation failure](../results/NoOOM.log) exposes a dependency on a later scan. See the [evidence limits](../README.md).

[Recovery](../Recovery.tla) preserves any reachable prefix, then chooses a stable commit or abort point. Commit requires acknowledgment, sufficient redundancy and a leader entry that has not been aggregated. Abort requires an active resync abort. After the cut, weak fairness applies to the listed drain actions. RecoveryDone requires settlement and AbortDone requires every live target to be absent or aborted. This excludes indefinite faults and does not require the cut itself to occur.

| Fault variant | Guard removed or weakened |
|---|---|
| [earlyAck](diagrams.md#case-earlyack) | Wait for participant replies before acknowledging success. |
| [noFence](diagrams.md#case-nofence) | Fence old ABORT after a new leader CHECK. |
| [skipRecheck](diagrams.md#case-19363) | Revalidate an absent result after concurrent resend. |
| [blindRefresh](diagrams.md#case-11925) | Recheck a negative refresh response against local state. |
| [noUncertain](diagrams.md#case-9677) | Preserve uncertainty after leader aggregation. |
| [unchangedMbs](diagrams.md#case-18428) | Advance the entry version on a prepared resend. |
| [noEpoch](diagrams.md#case-15408) | Reject messages from an earlier epoch of the same XID. |
| [abortReady](diagrams.md#case-7761), [commitDuringAbort](diagrams.md#case-commitduringabort) | Exclude competing decisions while abort owns a pin. |
| [noValidation](diagrams.md#case-16535) | Reject an obsolete ULT after cleanup. |
| [earlyVisible](diagrams.md#case-earlyvisible) | Keep both CPD updates invisible until completion. |
| [noRescan](diagrams.md#case-cos) | Provide an effective recovery scan after allocation failure. |

Run `./verify.sh` from the repository root. It checks the default configurations, expected invariant violations and a temporal counterexample. The [saved output](../results/verify.txt) and [traces](../results) are historical. Earlier source profiles may differ from the current modules. See [the latest review](../audit/README.md) for the revision used by each comparison.

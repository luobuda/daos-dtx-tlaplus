# Source review of six proposed DTX failures

> Source notes · [Current review](../README.md) · [TLC results](../review/results.md)

**Earlier disposition at [a00e3a68c](https://github.com/daos-stack/daos/tree/a00e3a68c35bdcbc81c80ad43547a7e8f1da3db0)**

The earlier P0 and P1 ratings are withdrawn. This page records the initial source review. Historical fixes and other authors' PRs are separate.

| Scenario | What the evidence establishes | Disposition |
|---|---|---|
| Equal epochs | Two isolated conflict checks can admit writes in a constructed cache state. | Keep the cache observation. Withdraw the double-commit claim. |
| Abort during pin | A non-owner can yield during abort. The local model grants it authority alongside a successful owner. | Normal resync and negative refresh paths check ownership. No demonstrated conflicting decision. |
| Stale map | The model supplies v1 after a restart that loses the CHECK fence. | No source path established for acquiring that stale state in this schedule. |
| Readmission | The model carries an old message through exclusion, reboot and readmission. | Message survival and admission are unproven. |
| Unchanged membership | Identical membership can skip a version update. | Regular CPD encodes the leader in slot zero. A change of leader changes the payload. |
| CoS allocation failure | The asynchronous path deliberately returns success and defers recovery. | Document the recovery dependency. Withdraw the permanent livelock claim. |

## Equal epochs

[EqualEpoch](../EqualEpoch.tla) starts with four read entries, evicts all four and checks whether both writes are admitted. Its only actions are Evict and Write. The property SerializableIfCommitted never observes transaction commit. The [cache probe](../serial/pressure.c) uses precomputed hashes, synthetic identities and an explicit pressure sequence. The 6/24 result counts permutations. Its repeated-read control blocks the example.

[PR #18814](https://github.com/daos-stack/daos/pull/18814) explains why different first servers can assign equal epochs. [Eviction](https://github.com/daos-stack/daos/blob/a00e3a68c/src/vos/vos_ts.c#L72) ignores the read timestamp helpers' return values. In a CPD, [P1](https://github.com/daos-stack/daos/blob/a00e3a68c/src/object/srv_obj.c#L5143) spreads the read set. [Fetch](https://github.com/daos-stack/daos/blob/a00e3a68c/src/vos/vos_io.c#L1844) can request a restart. [P3](https://github.com/daos-stack/daos/blob/a00e3a68c/src/object/srv_obj.c#L5340) precedes [P5](https://github.com/daos-stack/daos/blob/a00e3a68c/src/object/srv_obj.c#L5430) and the [write check](https://github.com/daos-stack/daos/blob/a00e3a68c/src/vos/vos_io.c#L2767). P1 does not prove another validation after P3. The subsequent [two-target checks](../review/README.md#replicated-cpd-review) model both votes and commits. Actual scheduling remains open.

## Abort during pin

[Local.LeaderEnd](../Local.tla) explicitly relaxes exclusion in the pinRace profile. [Detach](https://github.com/daos-stack/daos/blob/a00e3a68c/src/vos/vos_dtx.c#L4441) documents concurrent abort. Overlap alone does not establish that a successful leader and an authorized abort can both decide.

* [Resync](https://github.com/daos-stack/daos/blob/a00e3a68c/src/dtx/dtx_resync.c#L285) rechecks DCI_RESYNC_ABORT. [dtx_check_prepare](https://github.com/daos-stack/daos/blob/a00e3a68c/src/vos/vos_dtx.c#L2315) returns INPROGRESS for a live owner or ongoing prepare.
* [Negative refresh](https://github.com/daos-stack/daos/blob/a00e3a68c/src/dtx/dtx_rpc.c#L1242) rechecks DCI_DEFAULT and skips abort on INPROGRESS.
* [Incoming ABORT](https://github.com/daos-stack/daos/blob/a00e3a68c/src/dtx/dtx_srv.c#L283) has a different path. [VOS](https://github.com/daos-stack/daos/blob/a00e3a68c/src/vos/vos_dtx.c#L3267) checks decision state, epoch, entry version and learned version. [Pinning](https://github.com/daos-stack/daos/blob/a00e3a68c/src/vos/vos_dtx.c#L3099) also requires an evictable pool and records needing release. The ordering of status flags alone supplies no legitimate competing sender.

## Old messages and membership

[Failover.MapReady](../nasf/Failover.tla) directly selects v1 or v3. The restart action retains old messages. Neither the map acquisition protocol nor transport delivery is modeled.

1. [Sender validation](https://github.com/daos-stack/daos/blob/a00e3a68c/src/dtx/dtx_srv.c#L161) requests synchronous refresh for a null map. A newer local version rejects a sender whose rank or target is outside UPIN and DRAIN. A non-null stale map is distinct from a missing map. The null-map check alone gives no global freshness guarantee.
2. Readmission can restore eligibility. [CaRT decoding](https://github.com/daos-stack/daos/blob/a00e3a68c/src/cart/crt_hg_proc.c#L755) checks the deadline. This does not establish the lifetime of a request already dispatched. The model also needs an entry that still passes VOS checks.
3. [Client commit](https://github.com/daos-stack/daos/blob/a00e3a68c/src/object/obj_tx.c#L2423) requests restart on a changed nonzero map for a retry or a transaction with reads. [Restart](https://github.com/daos-stack/daos/blob/a00e3a68c/src/object/obj_tx.c#L2750) clears the epoch. It does not guarantee global uniqueness. A [distributed mismatch](https://github.com/daos-stack/daos/blob/a00e3a68c/src/object/srv_obj.c#L2957) returns INPROGRESS. [Identical MBS](https://github.com/daos-stack/daos/blob/a00e3a68c/src/object/srv_obj.c#L2941) can skip refresh, but this does not bypass the separate ABORT checks. [Cluster](../Cluster.tla) permits the same-epoch resend and explicitly relaxes the version requirement in unchangedMbs.

## CoS, visibility and progress

The following describes the first asynchronous attempt, with no earlier synchronous commit attempt.

```text
Prepared
  ├─ async → CoS insertion succeeds → mark M → queued work
  ├─ async → allocation fails       → return 0 at P → recovery deferred
  ├─ sync  → mark M → direct commit → on failure may try CoS
  └─ resync commit decision → mark M → recovery drives commit
```

[Leader end](https://github.com/daos-stack/daos/blob/a00e3a68c/src/dtx/dtx_common.c#L1281) marks committable after successful asynchronous insertion. [Synchronous commit](https://github.com/daos-stack/daos/blob/a00e3a68c/src/dtx/dtx_common.c#L1357) marks it first. If that attempt falls back to cache, M can already be set. [DCI_RESYNC_COMMIT](https://github.com/daos-stack/daos/blob/a00e3a68c/src/vos/vos_dtx.c#L2481) also sets M directly. [VOS visibility](https://github.com/daos-stack/daos/blob/a00e3a68c/src/vos/vos_internal.h#L1727) uses this flag as commit evidence. CoS also supports [piggyback](https://github.com/daos-stack/daos/blob/a00e3a68c/src/dtx/dtx_cos.c#L497). M alone does not identify a unique worker or prove queue membership.

[PR #15408](https://github.com/daos-stack/daos/commit/35ee55e4aab127675a61458793b250830f7b616d) changed the fallback. [DTX26](https://github.com/daos-stack/daos/blob/a00e3a68c/src/tests/suite/daos_dist_tx.c#L1551) suppresses marking, asserts an old ordinary read and triggers recovery. It does not inject allocator failure. [Cleanup](https://github.com/daos-stack/daos/blob/a00e3a68c/src/dtx/dtx_common.c#L254) skips ordinary local leader entries. [Resync filtering](https://github.com/daos-stack/daos/blob/a00e3a68c/src/dtx/dtx_resync.c#L620) depends on version and startup epoch.

[Recovery](../Recovery.tla) assumes weak fairness for RecoverOOM, which [Cluster](../Cluster.tla) implements through Reopen. The noRescan variant disables that action. The passing case assumes recovery and the failing case removes it. Neither result determines whether the real system schedules recovery after memory pressure subsides. The availability window and the liveness claim are distinct.

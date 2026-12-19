# Model assumptions and source evidence

These models reflect my [current understanding](../README.md) of six scenarios at DAOS a00e3a68c. The review combines the [source paths](../archive/source-notes.md) with [TLC results and reproducible configurations](results.md). No DAOS binaries were built or run for this review.

## Model index

| Model | Sample traces |
|---|---|
| Handoff | [Async recovery](examples/event-async.log) · [Synchronous fallback](examples/event-sync.log) |
| Pin | [Follower overlap](examples/pin-timeout-NoOverlap.log) · [Leader recheck](examples/pin-resync-NoReject.log) |
| Authority | [Fresh map](examples/map-fresh.log) · [Recovery ordering](examples/map-barrier.log) |
| Resend | [Leader change](examples/mbs-NoSwitch.log) · [Same leader](examples/mbs-NoSkip.log) |
| CpdCycle | [Two targets](examples/peerHot.log) · [Peer veto](examples/peer-veto.log) |

## Replicated CPD review

The previous model let Votes choose success without evaluating another target. For ordinary healthy replicated shards, [dc_tx_classify_common](https://github.com/daos-stack/daos/blob/a00e3a68c/src/object/obj_tx.c#L1347-L1455) builds per-target read and write lists. [P1](https://github.com/daos-stack/daos/blob/a00e3a68c/src/object/srv_obj.c#L5143) spreads the local read list. The peer profiles in CpdCycle now require an independent prepared vote for each write. Each target must pass its own conflict checks.

~~~text
First target         Second target                 Global result
admits A and B       original stamps retained      both vetoed
admits A and B       reverse eviction order        both vetoed
admits A and B       S before X and D before Y     both can commit
~~~

| Second target | Check | Result |
|---|---|---|
| Resident | [1,544 states](examples/peerResident.log) | No cycle. A [separate witness](examples/peer-veto.log) reaches two vetoes after local admission. |
| Reverse order | [1,640 states](examples/peerReverse.log) | No cycle. |
| Independent eviction | [Two commits](examples/peerHot.log) | Both targets keep B in bucket 1 and A in bucket 2. Both transactions read zero. |
| Independent eviction | [6,914 states](examples/peer-votes.log) | Every modeled M or C has a positive peer vote. |

These runs select the same two healthy targets for all four keys. They assume successful P1 on both, a higher ancestor timestamp on each and both bulk waits spanning the pressure interval. They abstract the second target’s initial stamps and explore its eviction order independently. They do not derive overlapping waits from actual scheduling, cache capacity, HLC assignment or RPC deadlines. The order counts are combinatorial and give no failure probability. The single-target runs below remain useful for isolating the cache behavior.

## Timestamp eviction and CPD

[CpdCycle](CpdCycle.tla) extends the earlier admission-only check. Two different XIDs have equal epochs from the input. The number 30 denotes an ordering class. No HLC collision frequency is assumed.

~~~text
A                         Target cache                     B
read X=0,D                sibling high already 31           read S,Y=0
P1 spread  ─────────────► X,D and S,Y registered ◄──────── P1 spread
P3 wait                   older touches S,X,D,Y            P3 wait
                          evict S then X → bucket 1 keeps B
                          evict D then Y → bucket 2 keeps A
validate → P5 write Y     both checks see own XID          validate → P5 write X
prepared → M → C                                           prepared → M → C
~~~

The two serial orders would require either B to see A's Y or A to see B's X. Both reads saw zero. OrderCheck covers all 24 permutations in the full-pressure case. Both checks allow writing exactly when S precedes X and D precedes Y, giving six orders. This agrees with the earlier [cache probe](../serial/pressure.c). Changing epochs, avoiding collisions, keeping entries resident or repeating the read set after eviction removes this witness. With a cold ancestor one P1 fails early.

The read paths are fixed to existing keys under a shared ancestor. Its low stamp remains below both writes. The model compresses unrelated pressure into four evictions and assumes both P3 waits overlap. It omits clock generation, other keys' write uncertainty, transport timeouts and other shards' detailed timestamp caches. In the original single-target profiles, Votes abstracts additional participant outcomes. In the peer profiles, an external success cannot override a peer veto. These limits matter for interpreting the two commits.

Source anchors under src/ include object/srv_obj.c 5143, 5340, 5407 and 5430, vos/vos_io.c 779, 1847 and 2767–2803, vos/vos_ts.c 72, 263 and 370–430, and vos/vos_ts.h 687–745 and 834–867. After a yield, handle validation and solo epoch renewal do not themselves replay distributed P1. The replay control tests an additional read pass.

## Pinning and abort authority

~~~text
resync query → resent owner attaches → DCI_RESYNC_ABORT → INPROGRESS
negative refresh reply → owner present → DCI_DEFAULT → skip
leader timeout → follower abort pins → follower detaches → release
~~~

[Pin](Pin.tla) begins with an existing prepared entry on evictable storage. The leader can attach between query and recheck. If resync reserves abort first, resent leader admission waits. A follower may detach during a pin without deciding global success. The [dual control](examples/pin-dual-NoBadAck.log) explicitly supplies an additional authorized ABORT on a successful leader. It tests the local status ordering and does not establish a sender. The model groups admission with attach and validation with marking. It excludes failures during those grouped steps and starts after preparation.

See dtx/dtx_common.c 1159 and 1253, dtx/dtx_resync.c 285, dtx/dtx_rpc.c 944 and 1242, vos/vos_dtx.c 1511, 1941, 2315, 2434, 2491, 3099, 3267 and 4441.

## Old messages and readmission

~~~text
A                  B                       C
ABORT v1 delayed   P                       P
excluded           CHECK v2 ─────────────► learned version 2
                   P reply ◄─────────────  reboot loses learned version
                   local recheck → M       fresh v2 rejects A
                                           stale v1 or readmitted v3 can admit A
~~~

[Authority](Authority.tla) assumes A's ABORT to B is lost. Local and service map versions advance separately. A reboot drops decoded requests. Retaining an undecoded request across a reboot is a conditional transport input. The oldPublication run also supplies a pre-exclusion map from outside the new incarnation. The ordinary fetch model assumes a current service reply. No such freshness proof is derived from a null-map check. The deadline control assumes expiration before decode. It makes no timing claim about real deployments.

For readmission, dtx/dtx_common.c 2518 describes the prior resync expectation. dtx/dtx_resync.c 925–953 advances the pool version after successful collective processing. rebuild/srv.c 356 takes the minimum across reporting servers excluding skipped ones. rebuild/scan.c 1541 waits for the global version. The barrier control requires C to have committed before A rejoins. This is stronger than checking a global version alone. Proving that implication for every skipped or pending entry would require a wider model. The unrestricted trace omits this ordering. Agreement compares B's decision M with C's abort, even before B persists C.

See dtx/dtx_srv.c 161 and 283, pool/srv_pool.c 9990, pool/srv_iv.c 1437, cart/crt_hg_proc.c 755 and vos/vos_dtx.c 2510 and 3267.

## CPD resend

~~~text
retry v1 → map changed → restart → clear epoch → choose epoch
  newer than prepared → distributed mismatch → INPROGRESS
  equal → same leader A → same bytes may retain v1
  equal → new leader B  → slot zero changes → refresh membership
~~~

[Resend](Resend.tla) covers an existing prepared entry, a retained XID, accepted leader selection and successful metadata writes. The equal-epoch restart is an input case. A matching old request passing local guards does not prove a concurrent sender. The changed-leader result follows independently from object/obj_tx.c 2189–2190 writing the target ID first. See also lines 1886, 2423 and 2753, object/srv_obj.c 2915–2969 and 5748–5800, and vos/vos_dtx.c 2589–2693. Collective and unrelated non-CPD layouts are outside this conclusion.

## CoS and recovery

~~~text
first async attempt → allocation fails → P without queue → success → old read possible
                                       → eligible scan → CHECK → recheck → M → C
sync → M → failure before remote commit → allocation fails → M without queue
                                       → peer refresh → peer C
                                       → restart → reindex P → eligible scan → C
~~~

[Handoff](Handoff.tla) represents a regular non-solo DTX with batching enabled. The synchronous failure branch selects zero remote commits, so partial-commit cleanup does not apply. A successful async insertion pairs marking with queue membership. The synchronous and resync paths also set M independently. M alone cannot identify the worker.

The first async failure returns zero at dtx/dtx_common.c 1300–1356. Sync marks first at 1357. dtx/dtx_rpc.c 600 and 843–900 allow classification failure before a remote commit. Cleanup skips ordinary leader entries at dtx/dtx_common.c 254. dtx/dtx_srv.c 396 calls dtx_cos_prio, which looks up existing work at dtx/dtx_cos.c 717. dtx/dtx_resync.c 165–181 passes P to CHECK and ignores M. Its drain calls dtx_obj_sync, which fetches queued work at dtx/dtx_common.c 2387. DTX26 at tests/suite/daos_dist_tx.c 1551–1595 illustrates the old read with suppressed marking. It does not inject allocation failure.

Spec assumes fair restoration, refresh, cleanup and successful enabled commit work. WithEvent adds a fair external scan trigger. An eligible scan settles the async case. Same-version scans can filter out an entry newer than startup. A live M without queue can survive repeated map scans in this model. Reboot clears volatile M and permits recovery under the selected startup epoch. These are conditional progress results for one group with reachable replicas. Read is the ordinary leader visibility projection. Neither the model nor the source comment proves the real system will remain stuck.

## Reproduction

Run `python3 review/run.py` at the repository root with Java and the local TLC jar. The runner validates the exit code and named predicate. A dash in the results means TLC completed without a violation. Named violations include deliberate reachability probes such as NoSuccess. A witness can stop exploration early. Counts on such runs vary with worker scheduling. Terminal states are allowed. These finite checks do not prove arbitrary concurrency.

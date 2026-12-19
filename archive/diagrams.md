# DTX model timelines

> Historical examples · [Current review](../README.md) · [TLC results](../review/results.md)

Read each diagram from top to bottom. Each column tracks a participant, data structure or task. A horizontal arrow shows a message or a state change. A downward arrow marks a local step. The loop symbol ↺ marks a repeated action.

**P** = prepared, **M** = committable, **C** = committed, **B** = aborting, **A** = aborted, **X** = marked corrupt. Letters in role names identify nodes.

These are abbreviated model scenarios. Some deliberately disable a guard, while others witness a reachable recovery step. A linked PR identifies related behavior. Backports share a diagram. See [the evidence table](../audit/bugfixes.md) for patch status and limits.

1. [Recovery and visibility](#group-1)

2. [Timestamp conflicts](#group-2)

3. [Collective CHECK](#group-3)

4. [Leadership and delayed messages](#group-4)

5. [Resync, refresh and rebuild](#group-5)

6. [Abort and durability](#group-6)

7. [Partial commit and replay](#group-7)

8. [CPD and RPC ownership](#group-8)

9. [Maintenance and shutdown](#group-9)

<a id="group-1"></a>

## Recovery and visibility

<a id="case-19819"></a>

### A committed key fails a conditional update

```text
Leader A        Follower B                Follower C
─────────────   ───────────────────────   ──────────
M  (ACK sent)   P                         P
crash ↓         P                         P
offline         new leader, P             P
                RESYNC ── CHECK ──────→   P
                P ←──── PREPARED ──────   P
                M ←──── REFRESH ───────   P
                M ───── COMMIT reply ─→   P → C
                M → C                     C
                read → bar                read → bar
                conditional update ↓
                DER_NONEXIST (wrong)
```

Before the crash, a punch at (2,1) was followed by a write of bar at (2,2). The old predicate ignores their minor order. Both survivors commit correctly. The erroneous existence test is a property evaluated after recovery. A single transaction can expose the same bug without a crash.

[Trace](../mvcc/logs/refresh-master.log) · [#19819](https://github.com/daos-stack/daos/pull/19819)

Related timelines

- [A later operation sees the wrong key state](#case-minor)

<a id="case-minor"></a>

### A later operation sees the wrong key state

```text
CPD operation   Ordered key state   Old existence test
─────────────   ─────────────────   ──────────────────
write (1,1)     foo                 present
punch (2,1)     absent              absent
put (2,2)       bar
update (2,3)    expect baz          DER_NONEXIST
```

Comparing minor epochs places the put after the punch. The conditional update should succeed.

[Trace](../mvcc/logs/master-punchD.log)

<a id="case-19832"></a>

### A punch inherits an update count

```text
Client            Write slot 1              Concurrent writer
───────────────   ───────────────────────   ─────────────────
DKEY 2 absent     empty
update DKEY 2 →   UPDATE, nr = 1
punch DKEY 1      unchanged (uses slot 2)   write DKEY 2
restart ↓         old count survives
DKEY 2 present    skip update
punch DKEY 1 →    PUNCH, nr = 1
encode RPC ←      expected nr = 0
```

Clear the reused slot before packing the second attempt. A nonzero count is the modeled failure. The test stops before actual wire decoding.

[Trace](../audit/logs/slot-local.log) · [#19832](https://github.com/daos-stack/daos/pull/19832)

Related timelines

- [A handle expires across a wait](#case-16535)

<a id="case-dirty"></a>

### A prepared version leaks to a reader

```text
Writer            Entry           Reader
───────────────   ─────────────   ─────────
stage write       P
no commit proof   bar exposed →   reads bar
```

Without commit evidence the reader must retry.

[Trace](../mvcc/logs/cluster-dirty.log)

<a id="case-stale"></a>

### A lagging participant serves the old value

```text
Leader           Participant   Reader
──────────────   ───────────   ─────────
ACK              P
decision known   old value →   reads foo
```

Retry or resolve the decision instead of returning the old value.

[Trace](../mvcc/logs/cluster-stale.log)

<a id="case-nobound"></a>

### A snapshot ignores uncertainty

```text
Writer             Reader window         Old value
────────────────   ───────────────────   ──────────
publish at e = 2   e = 1, bound = 2      foo
                   write inside window
                   skip restart          return foo
```

Respect the uncertainty bound and restart when the published write falls inside it.

[Trace](../mvcc/logs/snapshot-noBound.log)

<a id="case-noreadts"></a>

### A successful read leaves no fence

```text
Reader              Timestamp cache         Writer
─────────────────   ─────────────────────   ────────────────
read foo at e = 3   no timestamp
                    conflict missed         prepare at e = 2
                    earlier version added   publish bar
```

A later reader already observed the old version. Record the read so the earlier writer cannot commit behind it.

[Trace](../mvcc/logs/snapshot-noReadTS.log)

<a id="case-skipwait"></a>

### A reader skips a prepared writer

```text
Writer             Key              Reader
────────────────   ──────────────   ───────────────
prepare at e = 2   pending change   read at e = 3
still pending      old version      skip wait
commit             new version      already saw old
```

Resolve an earlier prepared writer before returning a value that depends on its outcome.

[Trace](../serial/logs/skipWait.log)

<a id="case-earlyvisible"></a>

### A partial CPD becomes visible

```text
Writer           CPD               Reader
──────────────   ───────────────   ────────────────
first write →    one of two
                 partial value →   sees first write
second write →   complete
```

Expose the operation set atomically.

[Trace](../results/earlyVisible.log)

<a id="group-2"></a>

## Timestamp conflicts

<a id="case-18814"></a>

### Eviction loses the other reader

**Scope** — Isolated conflict checks only. This model has no commit action.

```text
Transaction A      Negative buckets         Transaction B
────────────────   ──────────────────────   ────────────────
read X, D          same epoch, two XIDs     read S, Y
                   evict S → bucket 1 = B
X read by A →      evict X → still B
                   evict D → bucket 2 = A
                   evict Y → still A        ← Y read by B
write Y admitted   both see own XID         write X admitted
A before B         cycle if both commit     B before A
```

[Two-target recheck](../review/README.md#replicated-cpd-review) — A peer retaining both read stamps vetoes both writes. A cycle remains possible in the model when both targets lose the relevant readers. Production timing remains unverified.

Both reads see zero. A must precede B because A read X, while B must precede A because B read Y. The isolated cache probe establishes write admission only. A higher ancestor timestamp and the two collisions are preconditions.

[Trace](../serial/logs/master.log) · [#18814](https://github.com/daos-stack/daos/pull/18814)

Related timelines

- [Two XIDs claim one epoch](#case-cpd)

<a id="case-cpd"></a>

### Two XIDs claim one epoch

```text
Transaction A   Read slot        Transaction B
─────────────   ──────────────   ─────────────
read K →        epoch e, XID A
                also accepts B   ← read K at e
prepare K       two sponsors     prepare K
```

The sameEpoch variant relaxes admission for a single key. The separate eviction experiment uses two keys and colliding buckets.

[Trace](../nasf/traces/Cpd-sameEpoch.txt) · [#18843](https://github.com/daos-stack/daos/pull/18843) · [#18814](https://github.com/daos-stack/daos/pull/18814)

Related timelines

- [Eviction loses the other reader](#case-18814)

<a id="group-3"></a>

## Collective CHECK

<a id="case-19779"></a>

### An unrelated shard masks missing members

```text
Resync           Members B and C      Other target
──────────────   ──────────────────   ─────────────────
no MBS           B absent, C absent   past GC watermark
force CHECK →    NONEXIST             EP_OLD
old scope ↓      both missing         included in scan
skip decision
member scope ↓   both missing         excluded
report absence
```

Limit the check to actual participants. The model retries if membership is unknown. The comparison assumes an accurate target bitmap.

[Trace](../audit/logs/rank-local.log) · [#19779](https://github.com/daos-stack/daos/pull/19779)

Related timelines

- [All members are missing but CHECK never finishes](#case-19745)
- [Busy evidence disappears during reduction](#case-lostbusy)
- [Aged history is treated as missing](#case-oldasmissing)

<a id="case-19745"></a>

### All members are missing but CHECK never finishes

```text
Resync          Member B    Member C
─────────────   ─────────   ─────────
force CHECK →   missing     missing
INPROGRESS ←    NONEXIST    NONEXIST
retry ↓         unchanged   unchanged
force CHECK →   missing     missing
INPROGRESS ↺    unchanged   unchanged
```

The spin variant keeps polling an unchanged all-missing result. Resolve definitive absence so the recovery loop can terminate.

[Trace](../nasf/traces/Collective-spin.txt) · [#19746](https://github.com/daos-stack/daos/pull/19746) · [#19745](https://github.com/daos-stack/daos/pull/19745)

<a id="case-lostbusy"></a>

### Busy evidence disappears during reduction

```text
Target B   Reducer             Target C
────────   ─────────────────   ─────────
busy →     INPROGRESS
           missing wins        ← missing
           incorrect absence
```

Keep the busy result ahead of missing evidence unless a commit decision is known.

[Trace](../nasf/traces/Collective-lostBusy.txt)

<a id="case-oldasmissing"></a>

### Aged history is treated as missing

```text
Target B   Reducer         Target C
────────   ─────────────   ─────────
aged →     watermark
           missing wins    ← missing
           false absence
```

Aggregation can remove a decision. Preserve the aged result instead of inferring absence.

[Trace](../nasf/traces/Collective-oldAsMissing.txt)

<a id="case-10771"></a>

### A complete redundancy group is lost

```text
Target 1     Target 2      Target 3
──────────   ───────────   ──────────
down         P             down
group lost   CHECK         group lost
             recheck → X
```

This witness reaches the corruption marker after loss of the entire group {1,3}. Exclusion alone is not evidence of a missing record.

[Trace](../results/NoCorrupt.log) · [#10771](https://github.com/daos-stack/daos/pull/10771) · [#10490](https://github.com/daos-stack/daos/pull/10490)

<a id="group-4"></a>

## Leadership and delayed messages

<a id="case-19567"></a>

### A delayed abort outlives the CHECK fence

```text
Former leader A       New leader B         Participant C
───────────────────   ──────────────────   ───────────────────
send ABORT                                 P
message delayed       CHECK ───────────→   P, fence v2
excluded              P                    restart ↓
offline               P                    volatile fence lost
                      M                    map v2 ready
old ABORT ─────────   ─────────────────→   P → B (aborting)
                      M                    B (disagreement)
```

The old policy accepts the delayed request after a participant restart. Check the sender against the exclusion map. The b28 backport #19568 shares this scenario. A stale v1 map, readmission at v3 and unchanged membership are separate assumptions.

[Trace](../nasf/traces/Failover-pre19828.txt) · [#19568](https://github.com/daos-stack/daos/pull/19568) · [#19567](https://github.com/daos-stack/daos/pull/19567) · [#19368](https://github.com/daos-stack/daos/pull/19368) · [#19367](https://github.com/daos-stack/daos/pull/19367)

Related timelines

- [A restarted target still uses v1](#case-stalemap)
- [An old message survives readmission](#case-readmit)
- [A prepared resend keeps an obsolete version](#case-18428)

<a id="case-stalemap"></a>

### A restarted target still uses v1

**Scope** — The model selects v1 directly after reboot.

```text
Former leader         Recovery           Participant
───────────────────   ────────────────   ───────────────────
ABORT delayed         CHECK v2 →         P, fence v2
excluded at v2        waiting            restart, lose fence
                      M                  load stale v1
deliver ABORT ─────   ───────────────→   sender looks valid
```

The [fresh fetch](../review/examples/map-fresh.log) blocks this trace. Installing an old map after reboot remains an external premise.

[Trace](../nasf/traces/Failover-staleMap.txt)

<a id="case-readmit"></a>

### An old message survives readmission

**Scope** — The model retains a message across reboot and selects v3 directly.

```text
Leader A           Pool map            Participant
────────────────   ─────────────────   ──────────────────
send ABORT         v1, A active        P
excluded           v2, A down          CHECK, then reboot
readmitted         v3, A active        fence gone
old ABORT ──────   ────────────────→   looks current
```

The [ordered control](../review/examples/map-barrier.log) blocks this trace. The original run assumes delivery across reboot and omits rebuild ordering.

[Trace](../nasf/traces/Failover-readmit.txt)

<a id="case-18428"></a>

### A prepared resend keeps an obsolete version

**Scope** — The model permits a same-epoch retry and weakens the participant reply guard.

```text
Former leader       New leader          Participant
─────────────────   ─────────────────   ─────────────
ABORT delayed       retry at v2 →       P at v1
                    reply received ←    P still at v1
late ABORT ─────→   ────────────────→   accept abort
                    M                   aborting
```

Withdrawn for [ordinary CPD leader changes](../review/README.md#cpd-resend). The new target ID changes membership slot zero. The identical payload premise fails before the proposed version skip.

[Trace](../results/unchangedMbs.log) · [#18458](https://github.com/daos-stack/daos/pull/18458) · [#18456](https://github.com/daos-stack/daos/pull/18456) · [#18428](https://github.com/daos-stack/daos/pull/18428) · [#17992](https://github.com/daos-stack/daos/pull/17992) · [#17989](https://github.com/daos-stack/daos/pull/17989) · [#17988](https://github.com/daos-stack/daos/pull/17988) · [#16613](https://github.com/daos-stack/daos/pull/16613) · [#16612](https://github.com/daos-stack/daos/pull/16612)

<a id="case-nofence"></a>

### CHECK fails to fence an old RPC

```text
Former leader      New leader          Participant
────────────────   ─────────────────   ────────────────
delay ABORT        CHECK →             P
                   positive reply ←    v2 fence missing
deliver ABORT ─→   ────────────────→   aborting
```

Retain the learned version so older requests cannot reverse the check.

[Trace](../results/noFence.log)

<a id="case-19517"></a>

### Resend and recovery disagree on authority

```text
Client             Candidates   Recovery
────────────────   ──────────   ────────────
retry after loss   A DOWN       elect
skip B             B DRAIN      select B
select C           C UPIN
contact C          C ≠ B        recover at B
```

The splitElection variant makes the client diverge. Use the same selection and ordering rules on both paths.

[Trace](../nasf/traces/Boot-splitElection.txt) · [#19547](https://github.com/daos-stack/daos/pull/19547) · [#19518](https://github.com/daos-stack/daos/pull/19518) · [#19517](https://github.com/daos-stack/daos/pull/19517)

Related timelines

- [Refresh skips the draining leader](#case-19662)

<a id="case-19662"></a>

### Refresh skips the draining leader

```text
Client retry        Map       Refresh election
─────────────────   ───────   ────────────────
first unavailable   A DOWN    skip A
choose B →          B DRAIN   skip B
                    C UPIN    choose C
decision at B       B ≠ C     ask C
```

The skipDrain variant models a server election that ignores DRAIN. Refresh and resend need the same eligibility rule.

[Trace](../nasf/traces/Boot-skipDrain.txt) · [#19663](https://github.com/daos-stack/daos/pull/19663) · [#19662](https://github.com/daos-stack/daos/pull/19662)

<a id="case-19363"></a>

### A stale CHECK drives the wrong decision

```text
Resync                    Participant    Resend
───────────────────────   ────────────   ──────────────
CHECK →                   missing
wait ↓                    prepare ←      retry
old answer                P              prepared reply
abort from stale result   B (aborting)   success → M
```

Fence delayed aborts, recheck before acting and serialize commit with abort.

[Trace](../results/skipRecheck.log) · [#19364](https://github.com/daos-stack/daos/pull/19364) · [#19363](https://github.com/daos-stack/daos/pull/19363) · [#19336](https://github.com/daos-stack/daos/pull/19336) · [#19314](https://github.com/daos-stack/daos/pull/19314) · [#19240](https://github.com/daos-stack/daos/pull/19240)

Related timelines

- [CHECK fails to fence an old RPC](#case-nofence)
- [Commit races an abort pin](#case-commitduringabort)

<a id="case-earlyack"></a>

### Success precedes the last reply

```text
Leader     Follower B   Follower C
────────   ──────────   ────────────
wait       P            writing
ACK sent   P            not prepared
```

Wait for all required prepare evidence before acknowledging the client.

[Trace](../results/earlyAck.log)

<a id="group-5"></a>

## Resync, refresh and rebuild

<a id="case-19780"></a>

### Shutdown frees a live worker context

```text
Stop caller       Resync worker    Context
───────────────   ──────────────   ──────────
running           active           allocated
request stop →    still active     referenced
free too soon →   has not exited   freed
unsafe overlap    active           freed
```

The noWait variant permits early release. Wait for worker exit before freeing its context. The production reachability of this overlap remains open.

[Trace](../nasf/traces/Boot-noWait.txt) · [#19780](https://github.com/daos-stack/daos/pull/19780)

Related timelines

- [Close overlaps a background worker](#case-16504)

<a id="case-19435"></a>

### A fast restart leaves recovery incomplete

```text
Engine          Recovery         Reader
─────────────   ──────────────   ────────────
restart at v2   index entries    blocked
map still v2    skip scan ↓      blocked
mark done       ready = false    unblock
                orphan remains   stale result
```

A same-version reboot still needs a scan. The related noGate variant releases a read while recovery is still in progress.

[Trace](../nasf/traces/Boot-skipScan.txt) · [#19475](https://github.com/daos-stack/daos/pull/19475) · [#19435](https://github.com/daos-stack/daos/pull/19435) · [#19366](https://github.com/daos-stack/daos/pull/19366) · [#19365](https://github.com/daos-stack/daos/pull/19365)

Related timelines

- [A read bypasses recovery](#case-nogate)
- [A stale CHECK drives the wrong decision](#case-19363)

<a id="case-nogate"></a>

### A read bypasses recovery

```text
Engine          Resync      Client
─────────────   ─────────   ──────────
restart         scanning    retry
forward early   not ready   stale read
```

Block new reads until recovery publishes readiness.

[Trace](../nasf/traces/Boot-noGate.txt)

<a id="case-16173"></a>

### A retryable error ends resync

```text
Worker       Network             Reader
──────────   ─────────────────   ───────────────────
scan →       temporary failure   blocked
skip retry   unresolved
mark done    no evidence         may read stale data
```

Retry recoverable errors and keep reads gated until recovery succeeds.

[Trace](../nasf/traces/Boot-skipNet.txt) · [#16175](https://github.com/daos-stack/daos/pull/16175) · [#16173](https://github.com/daos-stack/daos/pull/16173)

Related timelines

- [An aged decision looks like absence](#case-9677)
- [A read bypasses recovery](#case-nogate)

<a id="case-16482"></a>

### Recovery leaves an orphan unresolved

```text
Recovery       Orphan          Rebuild
────────────   ─────────────   ───────────
scan           present         blocked
skip cleanup   still present
mark done      unresolved      scan starts
```

Resolve the orphan before allowing rebuild.

[Trace](../nasf/traces/Boot-skipOrphan.txt) · [#16483](https://github.com/daos-stack/daos/pull/16483) · [#16482](https://github.com/daos-stack/daos/pull/16482)

<a id="case-18576"></a>

### Rebuild crosses the recovery barrier

```text
Recovery         Local data      Rebuild
──────────────   ─────────────   ─────────────
scan pending     unresolved      start
orphan present   uncommitted →   copy too soon
finish later     resolved        dirty copy
```

Wait for recovery and exclude uncommitted versions.

[Trace](../nasf/traces/Boot-earlyRebuild.txt) · [#19238](https://github.com/daos-stack/daos/pull/19238) · [#18577](https://github.com/daos-stack/daos/pull/18577) · [#18576](https://github.com/daos-stack/daos/pull/18576) · [#15186](https://github.com/daos-stack/daos/pull/15186) · [#15185](https://github.com/daos-stack/daos/pull/15185) · [#4133](https://github.com/daos-stack/daos/pull/4133)

<a id="case-9677"></a>

### An aged decision looks like absence

```text
New leader     Refresh RPC   Participant
────────────   ───────────   ───────────
commit                       P
aggregate      ← ask         P
history gone   NONEXIST →    abort
```

Return uncertainty at the aggregation boundary. A missing record alone cannot undo a prior commit.

[Trace](../results/noUncertain.log) · [#9677](https://github.com/daos-stack/daos/pull/9677) · [#9567](https://github.com/daos-stack/daos/pull/9567) · [#8746](https://github.com/daos-stack/daos/pull/8746) · [#8600](https://github.com/daos-stack/daos/pull/8600)

Related timelines

- [A retryable error ends resync](#case-16173)
- [A read bypasses recovery](#case-nogate)

<a id="case-11925"></a>

### A delayed negative reply crosses commit

```text
Refresh            Participant   Commit
────────────────   ───────────   ─────────────────
ask →              P
request pending    P → C         deliver
header collected   C
NONEXIST →         undo C        already committed
```

Recheck local state before applying the reply.

[Trace](../nasf/traces/Partial-staleNegative.txt) · [#11925](https://github.com/daos-stack/daos/pull/11925) · [#10773](https://github.com/daos-stack/daos/pull/10773) · [#10594](https://github.com/daos-stack/daos/pull/10594) · [#6988](https://github.com/daos-stack/daos/pull/6988) · [#6916](https://github.com/daos-stack/daos/pull/6916)

<a id="case-cos"></a>

### An acknowledged transaction stays prepared

**Scope** — The noRescan variant disables RecoverOOM. The loop depends on this change.

```text
Leader              CoS queue           Participant
─────────────────   ─────────────────   ───────────
P                   allocation fails    P
ACK sent            no queued work      P
P ←──────────────   REFRESH ─────────   P
PREPARED ───────→   ────────────────→   retry
P                   no effective scan   REFRESH ↺
```

[Recovery recheck](../review/README.md#cos-and-recovery) — A qualifying scan settles the first asynchronous failure under fair processing. Same-version scans can skip it. Synchronous failure followed by failed insertion starts at M and needs separate analysis. No permanent stall has been established.

[Trace](../results/noRescan.log)

<a id="group-6"></a>

## Abort and durability

<a id="case-19696"></a>

### Abort arrives while the WAL is pending

```text
Owner ULT         Abort path              WAL
───────────────   ─────────────────────   ───────────────
prepare →                                 write in flight
yield ↓           request ABORT           pending
waiting           defer to owner          success
resume ←          abort pending           durable
release records   prepared flag missing   durable
```

On success restore prepare evidence before releasing records. The other Wal variants check double undo, rollback of a separate CoS transaction and a dangling handle.

[Trace](../nasf/traces/Wal-lostPrepared.txt) · [#19697](https://github.com/daos-stack/daos/pull/19697) · [#19696](https://github.com/daos-stack/daos/pull/19696) · [#12975](https://github.com/daos-stack/daos/pull/12975) · [#12974](https://github.com/daos-stack/daos/pull/12974)

Related timelines

- [WAL failure already undid the local change](#case-walundo)
- [A deferred abort rolls back another decision](#case-walcos)
- [A handle survives record release](#case-walhandle)
- [Prepare takes over a deferred abort](#case-12777)
- [Abort yields while the owner finishes](#case-pin)

<a id="case-walundo"></a>

### WAL failure already undid the local change

```text
WAL             Abort path        Records
─────────────   ───────────────   ───────────
write pending   defer             attached
failure         resume            rolled back
                release again →   second undo
```

Do not repeat rollback after WAL failure.

[Trace](../nasf/traces/Wal-doubleUndo.txt)

<a id="case-walcos"></a>

### A deferred abort rolls back another decision

```text
Transaction A   Shared WAL      CoS transaction B
─────────────   ─────────────   ─────────────────
prepare         write A and B   commit
abort pending   success         durable
cleanup         post step       commit flag lost
```

An abort for A cannot erase the successful CoS outcome for B.

[Trace](../nasf/traces/Wal-rollbackCos.txt)

<a id="case-walhandle"></a>

### A handle survives record release

```text
Abort path   Records    Handle
──────────   ────────   ──────────────
release      attached   live
error        freed      still attached
```

Detach the handle even when forced release fails.

[Trace](../nasf/traces/Wal-dangling.txt)

<a id="case-12777"></a>

### Prepare takes over a deferred abort

```text
Original ULT   WAL             Abort ULT
────────────   ─────────────   ─────────────
preparing      pending         request abort
waiting        pending         defer
resume ←       result ready
handle abort   outcome known
```

The witness reaches deferred handling. Preserve prepare evidence until the outcome is known.

[Trace](../results/NoDeferred.log) · [#12777](https://github.com/daos-stack/daos/pull/12777) · [#12689](https://github.com/daos-stack/daos/pull/12689)

<a id="case-pin"></a>

### Abort yields while the owner finishes

**Scope** — The model explicitly grants a competing abort. The resync and refresh ownership checks are absent here.

```text
Abort ULT       DTX entry            Owner ULT
─────────────   ──────────────────   ──────────────
claim abort →   prepared, aborting   active
pin yields ↓    both flags set       check status
waiting         prepared observed    finish success
still pinning   M plus active pin    done
```

[Ownership recheck](../review/README.md#pinning-and-abort-authority) — The trace supplies a competing sender. Resync and negative refresh skip an owned entry. A follower detaching during abort does not establish a successful leader decision.

[Trace](../results/pinRace.log)

<a id="case-commitduringabort"></a>

### Commit races an abort pin

```text
Abort ULT     Entry         Commit ULT
───────────   ───────────   ─────────────
claim abort   aborting
yield ↓       pin pending   commit starts
              overlap
```

Treat the abort flag as an exclusion guard throughout the pin wait.

[Trace](../results/commitDuringAbort.log)

<a id="case-13827"></a>

### A failed pin must allow another attempt

```text
Abort       Pin         Entry
─────────   ─────────   ──────────────
claim →     attempt     aborting
failure ←   failed      clear aborting
retry →     pin again   claimed
```

This is a reachability witness. A second pin attempt is the desired behavior.

[Trace](../results/NoPinRetry.log) · [#13827](https://github.com/daos-stack/daos/pull/13827)

<a id="case-7761"></a>

### Abort starts after a protected decision

```text
Owner      Entry            Abort
────────   ──────────────   ────────
finish →   M
           protected        request
           abort starts ←   accepted
```

Reject abort once the entry has a protected decision.

[Trace](../results/abortReady.log) · [#7761](https://github.com/daos-stack/daos/pull/7761)

<a id="case-15408"></a>

### An old epoch hits a reused XID

```text
Old request         Entry            New attempt
─────────────────   ──────────────   ──────────────
abort delayed       XID x, epoch 1
                    replace ←        XID x, epoch 2
deliver epoch 1 →   abort epoch 2    wrong attempt
```

Check epoch as well as XID before acting.

[Trace](../results/noEpoch.log) · [#15409](https://github.com/daos-stack/daos/pull/15409) · [#15408](https://github.com/daos-stack/daos/pull/15408)

<a id="case-18141"></a>

### A retry reuses an aborted backend transaction

```text
DTX commit          Backend                Space
─────────────────   ────────────────────   ─────────
dispatch →          active                 low
attempt commit      abort ←                exhausted
reserve for retry   aborted                reserved
retry →             reuse invalid handle   available
```

The invalidTx variant models one retry. Start a valid backend transaction after rollback. Reserving space alone does not restore the aborted transaction.

[Trace](../nasf/traces/Dispatch-invalidTx.txt) · [#18141](https://github.com/daos-stack/daos/pull/18141) · [#3549](https://github.com/daos-stack/daos/pull/3549)

<a id="case-19822"></a>

### A late BIO overwrites acknowledged data

```text
Writer A             VEA block       Writer B
──────────────────   ─────────────   ────────────────
post async write     owned by A
abort, I/O pending   cancel → free
still pending        owned by B      reserve
still pending        disk = B        commit, ACK
late completion →    disk = A        ACK already sent
```

Drain outstanding BIO before cancellation. A failed wait alone cannot establish that the write has finished.

[Early cancellation](../audit/logs/old-bio.log) · [Wait failure](../audit/logs/wait-error.log) · [#19822](https://github.com/daos-stack/daos/pull/19822)

<a id="group-7"></a>

## Partial commit and replay

<a id="case-15335"></a>

### A completed header hides a missed commit

```text
Leader              Follower B   Follower C
─────────────────   ──────────   ─────────────
send commit →       C            P, missed RPC
mark complete       C            P
restart ↓           C            P
no retry evidence   C            P
```

Keep a partial header until the missing participant catches up.

[Trace](../nasf/traces/Partial-dropHeader.txt) · [#15399](https://github.com/daos-stack/daos/pull/15399) · [#15335](https://github.com/daos-stack/daos/pull/15335)

<a id="case-9316"></a>

### Rollback crosses partial commit

```text
Leader            Follower B   Follower C
───────────────   ──────────   ──────────
partial header    C            P
rollback ↓        C            P
decision undone   still C      P
```

Keep the decision and retry the missing commit.

[Trace](../nasf/traces/Partial-undoPartial.txt) · [#9316](https://github.com/daos-stack/daos/pull/9316)

<a id="case-9904"></a>

### CHECK runs before reindex

```text
Disk            Index               Resync
─────────────   ─────────────────   ─────────────
prepared        pending             CHECK
record exists   empty               false absence
                no scheduled load   wait forever
```

Early absence and an unscheduled index are alternative failures. Schedule indexing and wait for readiness.

[Index stall](../nasf/traces/Replay-noIndex.txt) · [Early absence](../nasf/traces/Replay-earlyMissing.txt) · [#9904](https://github.com/daos-stack/daos/pull/9904)

<a id="case-15883"></a>

### Legacy replay trusts stale records

```text
Old format          Loader             Commit
─────────────────   ────────────────   ───────────
partial header →    load header
obsolete record →   retain record
                    forward record →   risk replay
```

Restore the header and skip legacy records that no longer belong to it.

[Trace](../nasf/traces/Replay-trustOld.txt) · [#15883](https://github.com/daos-stack/daos/pull/15883) · [#15882](https://github.com/daos-stack/daos/pull/15882)

<a id="case-15858"></a>

### A partial header keeps released records

```text
Commit            Header               Recovery
───────────────   ──────────────────   ─────────────
release payload   partial
                  stale pointer →      load record
                  header plus record   unsafe replay
```

Restore header-only evidence for partial commits.

[Trace](../nasf/traces/Replay-retainRecords.txt) · [#15858](https://github.com/daos-stack/daos/pull/15858) · [#15857](https://github.com/daos-stack/daos/pull/15857)

<a id="case-15942"></a>

### Failure clears a release obligation

```text
Replay          Record           Commit
─────────────   ──────────────   ─────────────────
load prepared   release due
local failure   clear too soon
resume          no obligation    zero applications
```

Retain the obligation until the record has been processed exactly once.

[Trace](../nasf/traces/Replay-clearEarly.txt) · [#15942](https://github.com/daos-stack/daos/pull/15942) · [#15941](https://github.com/daos-stack/daos/pull/15941)

<a id="case-7966"></a>

### Reindex loses the prepared state

```text
Disk         Reindex         CHECK
──────────   ─────────────   ────────
prepared →   load entry
             active only →   misses P
```

Restore the prepared status of durable prepared entries.

[Trace](../nasf/traces/Replay-notPrepared.txt) · [#7966](https://github.com/daos-stack/daos/pull/7966)

<a id="case-2084"></a>

### Reindex resurrects a discarded entry

```text
Disk                 Reindex       Lookup
──────────────────   ───────────   ────────
aborted or invalid   scan
                     install P →   prepared
```

Skip aborted and invalid entries when rebuilding the index.

[Trace](../nasf/traces/Replay-resurrect.txt) · [#2084](https://github.com/daos-stack/daos/pull/2084) · [#2067](https://github.com/daos-stack/daos/pull/2067)

<a id="group-8"></a>

## CPD and RPC ownership

<a id="case-16535"></a>

### A handle expires across a wait

```text
CPD owner        Handle            Abort path
──────────────   ───────────────   ──────────
pack request     valid
wait ↓           invalidated ←     abort
resume           invalid
prepare anyway   stale reference
```

Verify ownership and handle validity after each yield.

[Trace](../nasf/traces/Cpd-reuse.txt) · [#18348](https://github.com/daos-stack/daos/pull/18348) · [#16536](https://github.com/daos-stack/daos/pull/16536) · [#16535](https://github.com/daos-stack/daos/pull/16535) · [#10617](https://github.com/daos-stack/daos/pull/10617) · [#10392](https://github.com/daos-stack/daos/pull/10392) · [#3526](https://github.com/daos-stack/daos/pull/3526)

<a id="case-14455"></a>

### A remote write is classified as a read

```text
Client       Leader                  Follower
──────────   ─────────────────────   ─────────────
pack CPD →   local read              remote write
             classify as read-only   modifies data
```

Inspect all subrequests when deciding whether a CPD modifies data.

[Trace](../nasf/traces/Cpd-readOnly.txt) · [#14495](https://github.com/daos-stack/daos/pull/14495) · [#14455](https://github.com/daos-stack/daos/pull/14455)

<a id="case-14127"></a>

### A local no-op loses durable evidence

```text
Leader        Local log         Follower
───────────   ───────────────   ────────────
local no-op   skip DTX record   prepare
complete      no evidence       data changed
```

Keep durable evidence even if the leader has no local modification.

[Trace](../nasf/traces/Cpd-noOp.txt) · [#14127](https://github.com/daos-stack/daos/pull/14127)

<a id="case-11723"></a>

### The pool map changes during a CPD

```text
CPD              Pool map        Prepare
──────────────   ─────────────   ─────────────────
pack             v1
wait ↓           advance to v2
resume with v1   v2              accept stale plan
```

Revalidate the map and restart when required.

[Trace](../nasf/traces/Cpd-sameMap.txt) · [#11723](https://github.com/daos-stack/daos/pull/11723) · [#7064](https://github.com/daos-stack/daos/pull/7064) · [#6978](https://github.com/daos-stack/daos/pull/6978)

<a id="case-13670"></a>

### Cleanup removes the new leader entry

```text
Cleanup ULT   Entry        Election
───────────   ──────────   ──────────────
start         follower
yield ↓       promoted ←   new leader
delete →      missing      authority lost
```

Recheck leadership after every wait.

[Trace](../nasf/traces/Owner-cleanupLeader.txt) · [#13670](https://github.com/daos-stack/daos/pull/13670) · [#13300](https://github.com/daos-stack/daos/pull/13300) · [#8387](https://github.com/daos-stack/daos/pull/8387) · [#8386](https://github.com/daos-stack/daos/pull/8386)

<a id="case-8615"></a>

### A yielded task leaves a TLS handle

```text
Owner ULT        Execution stream   Next ULT
──────────────   ────────────────   ────────────────
install handle   TLS = old
yield ↓          still old          runs
                 stale handle →     sees old context
```

Clear the thread-local handle before yielding.

[Trace](../nasf/traces/Owner-tls.txt) · [#8615](https://github.com/daos-stack/daos/pull/8615)

<a id="case-7967"></a>

### Cleanup targets a replacement slot

```text
Old ULT     Slot             New owner
─────────   ──────────────   ──────────
wait ↓      old entry
            old removed
            new entry ←      reuse slot
cleanup →   new entry lost
```

Recheck slot ownership after resumption.

[Trace](../nasf/traces/Owner-wrongSlot.txt) · [#7967](https://github.com/daos-stack/daos/pull/7967) · [#7924](https://github.com/daos-stack/daos/pull/7924) · [#6761](https://github.com/daos-stack/daos/pull/6761)

<a id="case-7824"></a>

### A forwarding task outlives its handle

```text
Owner        Shared handle   Forwarder
──────────   ─────────────   ─────────────
dispatch →   live            running
return       freed           still running
             invalid ←       access
```

Keep the shared handle alive until the child exits.

[Trace](../nasf/traces/Owner-freeChild.txt) · [#7824](https://github.com/daos-stack/daos/pull/7824) · [#7650](https://github.com/daos-stack/daos/pull/7650)

<a id="case-7762"></a>

### The peer already completed the request

```text
Owner           Entry            Peer
─────────────   ──────────────   ──────
wait ↓          active
                C ←              commit
resume          C
execute again   duplicate work
```

Recheck completion before repeating work.

[Trace](../nasf/traces/Owner-again.txt) · [#7762](https://github.com/daos-stack/daos/pull/7762)

<a id="case-4791"></a>

### A resend creates a second owner

```text
Original RPC      Entry          Resend
───────────────   ────────────   ───────────
start             active
prepare pending   one owner      arrives
still running     two owners ←   start again
```

A resend must not gain a second execution right.

[Trace](../nasf/traces/Dispatch-secondOwner.txt) · [#4791](https://github.com/daos-stack/daos/pull/4791)

<a id="case-3506"></a>

### One XID appears twice in dispatch

```text
Sender         RPC payload   Target
────────────   ───────────   ──────────
pack x         x
pack x again   x, x →        two copies
```

Deduplicate XIDs per target before dispatch.

[Trace](../nasf/traces/Dispatch-duplicateId.txt) · [#3506](https://github.com/daos-stack/daos/pull/3506)

<a id="case-3114"></a>

### A send failure signals completion twice

```text
Callback       Completion   Caller
────────────   ──────────   ────────────
send error →   signal 1
               signal 2 ←   same failure
```

Give one path responsibility for notification.

[Trace](../nasf/traces/Dispatch-doubleSignal.txt) · [#3114](https://github.com/daos-stack/daos/pull/3114)

<a id="group-9"></a>

## Maintenance and shutdown

<a id="case-17379"></a>

### Insertion precedes count publication

```text
Commit           Index       Counter
──────────────   ─────────   ───────
begin            empty       0
insert entry →   one entry   0
yield ↓          visible     still 0
```

Publish the insertion and count together.

[Trace](../nasf/traces/Maintenance-yieldCount.txt) · [#17379](https://github.com/daos-stack/daos/pull/17379)

<a id="case-17142"></a>

### Aggregation subtracts an unindexed record

```text
Reindex       Disk             Aggregation
───────────   ──────────────   ───────────
count = 0     record pending
not indexed   remove ←         aggregate
count = -1    absent           decremented
```

Only subtract entries already included in the index count.

[Trace](../nasf/traces/Maintenance-underflow.txt) · [#17142](https://github.com/daos-stack/daos/pull/17142)

<a id="case-16725"></a>

### A container is queued twice

```text
Worker            Queue        Flush retry
───────────────   ──────────   ───────────
take item →       empty
still running     one item ←   enqueue
enqueue again →   two copies
```

Check membership again before requeueing.

[Trace](../nasf/traces/Maintenance-duplicate.txt) · [#16726](https://github.com/daos-stack/daos/pull/16726) · [#16725](https://github.com/daos-stack/daos/pull/16725)

<a id="case-16668"></a>

### A flush retry revives a closing container

```text
Close          Queue            Flush
────────────   ──────────────   ─────────
begin stop →   remove item      in flight
closing        empty            failure
closing        item returns ←   retry
```

Do not register a stopping container for batched commit.

[Trace](../nasf/traces/Maintenance-flushStop.txt) · [#16669](https://github.com/daos-stack/daos/pull/16669) · [#16668](https://github.com/daos-stack/daos/pull/16668) · [#16356](https://github.com/daos-stack/daos/pull/16356) · [#16355](https://github.com/daos-stack/daos/pull/16355)

<a id="case-16504"></a>

### Close overlaps a background worker

```text
Worker             Container          Close
────────────────   ────────────────   ───────────
take work          open
yield ↓            reference needed   begin close
resume             closing            unregister
requeue too late   closing
```

Hold a reference while waiting and recheck registration after resuming. Missing a reference and late requeue are distinct variants.

[Trace](../nasf/traces/Maintenance-requeue.txt) · [#16505](https://github.com/daos-stack/daos/pull/16505) · [#16504](https://github.com/daos-stack/daos/pull/16504)

Related timelines

- [A worker loses its lifetime reference](#case-slotref)

<a id="case-slotref"></a>

### A worker loses its lifetime reference

```text
Worker              Container     Close
─────────────────   ───────────   ────────────────
take work           open
yield without ref   unprotected   close
still active        closing       release possible
```

Hold a reference for the full lifetime of background work.

[Trace](../nasf/traces/Maintenance-noRef.txt)

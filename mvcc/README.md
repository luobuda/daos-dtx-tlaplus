# MVCC and conditional operations within a CPD

> Historical examples · [Current review](../README.md) · [TLC results](../review/results.md)

The original experiment compared [002400979](https://github.com/daos-stack/daos/commit/002400979aab2aac807377aec72b730c1b6808b5) with [PR #19819](https://github.com/daos-stack/daos/pull/19819). The [patch snapshot](19819.patch) contains the diff from Wang Shilong’s [upstream commit](https://github.com/daos-stack/daos/commit/b492cad6ae1bbe7c6c8c355751aba124436fc8f5). The same example was checked in the [later audit](../audit/README.md).

## Why minor epochs matter

A compound request can apply several operations at one major epoch. Their minor epochs determine the order. A conditional update must observe a write that follows a punch, even when both share the same major epoch.

| Major, minor | Operation | Expected value | Earlier predicate | Patched predicate |
|---|---|---|---|---|
| 1, 1 | Initial write | foo | Present | Present |
| 2, 1 | Punch | Absent | Success | Success |
| 2, 2 | Unconditional write | bar | Success | Success |
| 2, 3 | Require both keys and update | baz | DER_NONEXIST | Success |

The [unconstrained search](logs/master-all.log) also finds a conditional AKEY punch, an insert and an update. [AKEY](logs/master-punchA.log) and [DKEY](logs/master-punchD.log) tests isolate the punch sequence. The patched [AKEY](logs/witness-punchA.log) and [DKEY](logs/witness-punchD.log) witnesses violate `NoBaz` by reading back the committed value. Incorrect conditional [inserts](logs/master-insertA.log) and [punches](logs/master-condD.log) share the same underlying ordering issue.

### Local operation ordering

```text
CPD operation   Ordered key state   Old existence test
─────────────   ─────────────────   ──────────────────
write (1,1)     foo                 present
punch (2,1)     absent              absent
put (2,2)       bar
update (2,3)    expect baz          DER_NONEXIST
```

Comparing minor epochs places the put after the punch. The conditional update should succeed.

### After leader failure and refresh

**P** = prepared, **M** = committable, **C** = committed, **B** = aborting, **A** = aborted, **X** = marked corrupt. Letters in role names identify nodes.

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

[Earlier trace](logs/refresh-master.log) · [Patched run](logs/refresh-pr.log) · [Both commits reachable](logs/refresh-witness.log)

Related scenarios include [A prepared version leaks to a reader](../archive/diagrams.md#case-dirty), [A lagging participant serves the old value](../archive/diagrams.md#case-stale), [A snapshot ignores uncertainty](../archive/diagrams.md#case-nobound), [A successful read leaves no fence](../archive/diagrams.md#case-noreadts).

## From C to TLC

[oracle.py](oracle.py) extracts ilog helpers and compiles them with a [driver](driver.c). It tests 64 inputs per version, including unreachable tuples, checks the later-epoch case and generates [ILogTable.tla](../ILogTable.tla). The [MVCC model](../MVCC.tla) compares that predicate with ordered key operations. [Snapshot](../Snapshot.tla) checks visibility and [ClusterRead](../ClusterRead.tla) adds reads around failover, resync and refresh.

The patched searches covered 3,375 MVCC states, 20,738 snapshot states, 47,300 cluster states and 65 states in the directed recovery case. See the [run summary](../audit/logs/mvcc.txt). These checks use extracted predicates and abstract operations. They do not run a DAOS client or server.

```sh
python3 -B mvcc/run.py
./test.sh MVCC
# Expected failure on the earlier predicate
./test.sh -config mvcc/logs/master-punchD.cfg MVCC
```

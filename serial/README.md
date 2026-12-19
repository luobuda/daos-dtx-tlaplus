# Timestamp eviction and serializability

> Historical examples · [Current review](../README.md) · [TLC results](../review/results.md)

## Two readers at one epoch

A reads X and D and writes Y. B reads S and Y and writes X. Initially X and Y are zero. Both transactions use epoch 30 with distinct XIDs. An earlier read of a sibling at epoch 31 raises the ancestor high timestamp. S and X share a negative bucket, as do D and Y.

1. Register the read sets. Older reads at epoch 20 adjust recency without lowering the timestamps.
2. Apply pressure with 524,288 distinct AKEYs. Evict S, X, D and Y in that order. S leaves B in the first bucket. X encounters a different reader at the same epoch, but the bucket retains B. The second bucket retains A.
3. Reload the entries. B writing X and A writing Y can each receive the same-reader exemption. If both transactions commit, neither serial ordering explains both reads of zero.

| Input | A writes Y | B writes X |
|---|---|---|
| Same epoch, no eviction | Reject | Reject |
| Same epoch, S X D Y eviction | Admit | Admit |
| A at 30, B at 29, same order | Admit | Reject |
| Same epoch, reverse order | Reject | Reject |
| Candidate policy, same epoch and forward order | Reject | Reject |

The [C output](logs/cache.txt) admits both writes for 6 of 24 relative orders. The [experimental patch](experiment.diff) admits both for zero orders. These counts describe constructed permutations. Re-registering the complete read set can block the example. The candidate removes the single-reader exemption when an equal timestamp represents multiple readers. Review zero-XID handling and false conflicts before using it.

[hlc_probe.py](hlc_probe.py) samples independent GURT clocks in two processes. Local monotonicity permits identical values across processes. The experiment cannot establish that two conflicting transactions will reach the same VOS timestamp table at that epoch. The [next test](../README.md) must observe the actual CPD read and commit paths.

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

Both reads see zero. A must precede B because A read X, while B must precede A because B read Y. The isolated cache probe establishes write admission only. A higher ancestor timestamp and the two collisions are preconditions.

See also [same-epoch admission](../archive/diagrams.md#case-cpd) and [waiting for a prepared writer](../archive/diagrams.md#case-skipwait).

## Source probes

[cache.py](cache.py) compiles VOS LRU and timestamp code, GURT list operations and Murmur64 under UBSan. [shim.h](shim.h) replaces external allocation, logging, TLS and selected identity and hashing interfaces. One collision test hashes distinct eight-byte inputs. Directed tests supply hash values directly.

The default capacities are 1,024 containers, 32,768 objects, 131,072 DKEYs and 524,288 AKEYs. Cases cover lookup promotion, peek, automatic and explicit eviction, repeated eviction, reallocation, negative buckets, ancestor and sibling conflicts, two write timestamps and 465 uncertainty windows. Allocation failures, complete pointer lifetimes and cross-engine recovery are outside this probe.

## Bounded exploration

[Multi](../Multi.tla) checks serial replay, epoch order and read fencing. [EqualEpoch](../EqualEpoch.tla) isolates the separate equal-epoch issue. See the [earlier policy trace](logs/master.log) and [candidate run](logs/multi.log).

| Workload | Distinct states |
|---|---:|
| Three transactions, two keys, one slot, two buckets | 14,542 |
| Three transactions, two keys, one slot, one bucket | 10,110 |
| Four transactions, two keys, one slot, two buckets | 309,138 |
| Six transactions and six keys in a ring, two slots, six buckets | 98,080 |

In [Multi.cfg](../Multi.cfg), N, Width, Capacity and Buckets are positive integers. Pattern `any` enumerates Width raised to the power 2N read/write choices. Pattern `ring` fixes the dependency cycle.

## Conditional induction

[induction.py](induction.py) uses Z3 to check local steps for arbitrary integer epochs. For a watched key, a read at epoch r observes version c. Its positive entry or negative bucket must preserve a read fence. An earlier conflicting writer cannot remain prepared or subsequently insert an earlier version. Any earlier committed writer must have epoch at most c. The checks also cover conservative retention of the top two write timestamps.

Under distinct transaction epochs, program order, read-your-writes, logical retention of committed versions, atomic commit across keys and complete conflict checks, applying the argument to each external read yields an epoch-ordered serial explanation. The [solver results](logs/proof.txt) establish the individual obligations under their premises. They leave equal-epoch ordering, range phantoms, version reclamation, strict serializability and refinement of the full C implementation open.

```sh
python3 -B serial/model.py
python3 -B serial/cache.py
python3 -B serial/induction.py
python3 -B serial/hlc_probe.py
# Run the first three and refresh their logs
./serial/run.sh
# Expected TLC exit code 12
./test.sh -config serial/logs/master.cfg EqualEpoch
```

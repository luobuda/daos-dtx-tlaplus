# TLC runs

All 63 runs matched their expected outcomes. 30 completed without a violation. The remaining 33 produced the requested trace.

A dash means the bounded check passed. A named predicate identifies an expected violation in that configuration. Some predicates deliberately deny a reachable event. For example, violating NoSuccess shows that a leader can succeed. Other traces depend on explicit environmental assumptions. See the [model guide](README.md) for the assumptions behind each run.

| Module | Case | Route | Spec | Checks | Expected violation | Distinct states |
|---|---|---|---|---|---|---:|
| Handoff | handoff-async | async | Spec | QueueSafe AsyncHandoff AfterScan QueuedProgress | - | 98 |
| Handoff | [event-async](examples/event-async.log) | async | WithEvent |  Progress | - | 98 |
| Handoff | handoff-sync | sync | Spec | QueueSafe AsyncHandoff AfterScan QueuedProgress | - | 57 |
| Handoff | [event-sync](examples/event-sync.log) | sync | WithEvent |  Progress | Progress | 57 |
| Handoff | handoff-restart | restart | Spec | QueueSafe AsyncHandoff AfterScan QueuedProgress | - | 116 |
| Handoff | event-restart | restart | WithEvent |  Progress | - | 116 |
| Handoff | handoff-syncBoot | syncBoot | Spec | QueueSafe AsyncHandoff AfterScan QueuedProgress | - | 101 |
| Handoff | event-syncBoot | syncBoot | WithEvent |  Progress | - | 101 |
| Handoff | stable | async | Spec |  Progress | Progress | 98 |
| Handoff | old | async | Spec | NewRead | NewRead | 15 |
| Handoff | orphan | async | Spec | NoOrphan | NoOrphan | 36 |
| Handoff | fallback | sync | Spec | NoFallbackGap | NoFallbackGap | 37 |
| Handoff | skip | sync | Spec | NoSkip | NoSkip | 57 |
| Handoff | sync-visible | sync | Spec | NewRead | - | 57 |
| Handoff | same-version | same | WithEvent |  Progress | Progress | 62 |
| CpdCycle | cycle-full | full | Spec | Published Serializable | Serializable | 762 |
| CpdCycle | cycle-prefix | prefix | Spec | Published Serializable | Serializable | 1818 |
| CpdCycle | cycle-unequal | unequal | Spec | Published Serializable | - | 674 |
| CpdCycle | cycle-cold | cold | Spec | Published Serializable | - | 11 |
| CpdCycle | cycle-distinct | distinct | Spec | Published Serializable | - | 386 |
| CpdCycle | cycle-resident | resident | Spec | Published Serializable | - | 290 |
| CpdCycle | cycle-replay | replay | Spec | Published Serializable | - | 386 |
| CpdCycle | publication | full | Spec | Published OrderCheck | - | 770 |
| CpdCycle | lost-owner | full | Spec | NoLostOwner | NoLostOwner | 157 |
| CpdCycle | one-commit | unequal | Spec | NoSingleCommit | NoSingleCommit | 458 |
| Authority | [map-fresh](examples/map-fresh.log) | fresh | Spec | Agreement | - | 155 |
| Authority | map-oldPublication | oldPublication | Spec | Agreement | Agreement | 194 |
| Authority | map-rejoin | rejoin | Spec | Agreement | Agreement | 362 |
| Authority | [map-barrier](examples/map-barrier.log) | barrier | Spec | Agreement | - | 225 |
| Authority | map-late | late | Spec | Agreement | - | 290 |
| Authority | map-lost | lost | Spec | Agreement | - | 231 |
| Authority | map-recheck | recheck | Spec | Agreement | - | 405 |
| Authority | map-noBoot | noBoot | Spec | Agreement | - | 195 |
| Authority | map-NoExcluded | fresh | Spec | NoExcluded | NoExcluded | 48 |
| Authority | map-NoFence | noBoot | Spec | NoFence | NoFence | 62 |
| Authority | map-NoTimeout | late | Spec | NoTimeout | NoTimeout | 67 |
| Authority | map-NoRecovery | barrier | Spec | NoRecovery | NoRecovery | 89 |
| Authority | map-NoAbort | fresh | Spec | NoAbort | NoAbort | 23 |
| Resend | mbs-stable | stable | Spec | MapGuard EpochGuard SwitchGuard NoOldAuthority | - | 6 |
| Resend | mbs-unrelated | unrelated | Spec | MapGuard EpochGuard SwitchGuard NoOldAuthority | - | 23 |
| Resend | mbs-excluded | excluded | Spec | MapGuard EpochGuard SwitchGuard NoOldAuthority | - | 23 |
| Resend | [mbs-NoSkip](examples/mbs-NoSkip.log) | unrelated | Spec | NoSkip | NoSkip | 21 |
| Resend | mbs-NoMismatch | excluded | Spec | NoMismatch | NoMismatch | 19 |
| Resend | [mbs-NoSwitch](examples/mbs-NoSwitch.log) | excluded | Spec | NoSwitch | NoSwitch | 21 |
| Resend | mbs-NeverPass | unrelated | Spec | NeverPass | NeverPass | 23 |
| Pin | pin-resync | resync | Spec | Safe Reserved | - | 14 |
| Pin | pin-refresh | refresh | Spec | Safe Reserved | - | 13 |
| Pin | pin-timeout | timeout | Spec | Safe Reserved | - | 14 |
| Pin | pin-excluded | excluded | Spec | Safe Reserved | - | 9 |
| Pin | [pin-resync-NoReject](examples/pin-resync-NoReject.log) | resync | Spec | NoReject | NoReject | 12 |
| Pin | pin-refresh-NoReject | refresh | Spec | NoReject | NoReject | 11 |
| Pin | pin-excluded-NoReject | excluded | Spec | NoReject | NoReject | 7 |
| Pin | pin-resync-NoAbort | resync | Spec | NoAbort | NoAbort | 14 |
| Pin | pin-refresh-NoAbort | refresh | Spec | NoAbort | NoAbort | 13 |
| Pin | pin-resync-NoSuccess | resync | Spec | NoSuccess | NoSuccess | 8 |
| Pin | [pin-timeout-NoOverlap](examples/pin-timeout-NoOverlap.log) | timeout | Spec | NoOverlap | NoOverlap | 9 |
| Pin | pin-timeout-NoRetry | timeout | Spec | NoRetry | NoRetry | 14 |
| Pin | [pin-dual-NoBadAck](examples/pin-dual-NoBadAck.log) | dual | Spec | NoBadAck | NoBadAck | 19 |
| CpdCycle | [peerResident](examples/peerResident.log) | peerResident | Spec | Published VoteSafety Serializable | - | 1544 |
| CpdCycle | [peerReverse](examples/peerReverse.log) | peerReverse | Spec | Published VoteSafety Serializable | - | 1640 |
| CpdCycle | [peerHot](examples/peerHot.log) | peerHot | Spec | Published VoteSafety Serializable | Serializable | 6904 |
| CpdCycle | [peer-veto](examples/peer-veto.log) | peerResident | Spec | NoPeerVeto | NoPeerVeto | 1538 |
| CpdCycle | [peer-votes](examples/peer-votes.log) | peerHot | Spec | Published VoteSafety | - | 6914 |

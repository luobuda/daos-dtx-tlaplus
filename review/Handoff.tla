---------------------------- MODULE Handoff ----------------------------
EXTENDS Naturals
CONSTANT Route
VARIABLE s
Sync == Route \in {"sync","syncBoot"}
Boot == Route \in {"restart","syncBoot"}
\* Two live prepared replicas. Ordinary non-solo transaction, one group.
Init == s = [pc |-> "end", leader |-> "P", peer |-> "P",
             ack |-> FALSE, queue |-> FALSE, failed |-> FALSE,
             memory |-> TRUE, read |-> "idle", ask |-> "idle",
             scan |-> "idle", cleanup |-> FALSE]
End ==
 /\ s.pc = "end"
 /\ s' = [s EXCEPT !.pc = IF Sync THEN "direct" ELSE "add",
                   !.leader = IF Sync THEN "M" ELSE @]
Direct ==
 /\ s.pc = "direct"
 /\ \E ok \in BOOLEAN :
    s' = [s EXCEPT !.pc = IF ok THEN "return" ELSE "add",
                   !.leader = IF ok THEN "C" ELSE @, !.peer = IF ok THEN "C" ELSE @]
\* dtx_common.c 1300-1356. Failed sync fallback already has M.
Cache ==
 /\ s.pc = "add"
 /\ \E ok \in BOOLEAN :
    s' = [s EXCEPT !.pc = "return", !.failed = ~ok, !.queue = ok,
                   !.memory = ok, !.leader = IF ok THEN "M" ELSE @]
Reply ==
 /\ s.pc = "return"
 /\ s' = [s EXCEPT !.ack = TRUE, !.pc = "done"]
Restore ==
 /\ ~s.memory
 /\ s' = [s EXCEPT !.memory = TRUE]
Read ==
 /\ s.ack /\ s.read = "idle" /\ s.scan = "idle"
 /\ s' = [s EXCEPT !.read = IF s.leader = "P" THEN "old" ELSE "new"]
\* DCI_REFRESH reports PREPARED or INPROGRESS to wait, M/C to commit.
Ask ==
 /\ s.ack /\ s.peer = "P" /\ s.ask = "idle" /\ s.memory
 /\ s' = [s EXCEPT !.ask = IF s.leader = "P" THEN "wait" ELSE "commit"]
Apply ==
 /\ s.ask # "idle"
 /\ s' = [s EXCEPT !.peer = IF s.ask = "commit" THEN "C" ELSE @, !.ask = "idle"]
\* Ordinary cleanup skips the leader. Toggle records repeated visits.
Cleanup ==
 /\ s.ack /\ s.memory /\ s.leader = "P" /\ s.scan = "idle"
 /\ s' = [s EXCEPT !.cleanup = ~@]
\* Explicit external event: map advance, or initial scan on engine restart.
Trigger ==
 /\ s.ack /\ s.memory /\ s.scan = "idle" /\ s.leader # "C"
 /\ s' = [s EXCEPT !.scan = "filter",
      !.leader = IF Boot THEN "P" ELSE @,
      !.queue = IF Boot THEN FALSE ELSE @]
Filter ==
 /\ s.scan = "filter"
 /\ LET version == IF Boot \/ Route = "same" THEN 1 ELSE 2
        start == IF Boot THEN 31 ELSE 20
    IN s' = [s EXCEPT !.scan = CASE version = 1 /\ 30 > start -> "filtered"
                                   [] OTHER -> IF s.leader = "P" THEN "check" ELSE "skipM"]
FinishSkip ==
 /\ s.scan \in {"skipM","filtered"}
 /\ s' = [s EXCEPT !.scan = "idle"]
Check ==
 /\ s.scan = "check" /\ s.peer \in {"P","C"}
 /\ s' = [s EXCEPT !.scan = "recheck"]
Recheck ==
 /\ s.scan = "recheck"
 /\ s' = [s EXCEPT !.scan = "drive", !.leader = IF @ = "P" THEN "M" ELSE @]
Commit ==
 /\ s.leader = "M" /\ s.memory /\ (s.queue \/ s.scan = "drive")
 /\ s' = [s EXCEPT !.leader = "C", !.peer = "C", !.queue = FALSE]
Next == End \/ Direct \/ Cache \/ Reply \/ Restore \/ Read \/ Ask \/ Apply
        \/ Cleanup \/ Trigger \/ Filter \/ FinishSkip \/ Check \/ Recheck \/ Commit
Spec == Init /\ [][Next]_s /\ WF_s(End) /\ WF_s(Direct) /\ WF_s(Cache)
        /\ WF_s(Reply) /\ WF_s(Restore) /\ WF_s(Ask) /\ WF_s(Apply)
        /\ WF_s(Cleanup) /\ WF_s(Filter) /\ WF_s(FinishSkip) /\ WF_s(Check) /\ WF_s(Recheck) /\ WF_s(Commit)
WithEvent == Spec /\ WF_s(Trigger)
QueueSafe == s.queue => s.leader = "M"
AsyncHandoff == ~Sync /\ s.pc = "return" /\ s.leader = "M" => s.queue
NoSkip == ~(s.failed /\ s.scan = "skipM" /\ s.peer = "C")
NewRead == s.read # "old"
NoFallbackGap == ~(s.ack /\ s.failed /\ s.leader = "M" /\ ~s.queue /\ s.scan = "idle")
NoOrphan == ~(s.ack /\ s.memory /\ s.failed /\ s.leader = "P" /\ s.cleanup /\ s.ask = "wait")
Settled == s.leader = "C" /\ s.peer = "C"
Progress == s.ack ~> Settled
AfterScan == (s.scan = "check") ~> Settled
QueuedProgress == s.queue ~> Settled
=============================================================================

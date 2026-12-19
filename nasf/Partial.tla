------------------------------ MODULE Partial ------------------------------
EXTENDS Naturals
CONSTANT Bug
VARIABLE p
\* Follower 1 committed, follower 2 missed commit. Its refresh can yield
\* before or after remote delivery. Separate data commit from durable header.
Init == p = [data |-> FALSE, header |-> "active", f2 |-> "P", crash |-> FALSE,
             refresh |-> "idle", undo |-> FALSE, removed |-> FALSE]
Local ==
  /\ ~p.data
  /\ p' = [p EXCEPT !.data = TRUE,
            !.header = IF p.f2 = "P" /\ Bug # "dropHeader" THEN "partial" ELSE "C"]
Crash ==
  /\ p.data /\ ~p.crash
  /\ p' = [p EXCEPT !.crash = TRUE, !.refresh = "idle"]
Retry ==
  /\ p.header = "partial" /\ p.f2 = "P"
  /\ p' = [p EXCEPT !.f2 = "C"]
Ack ==
  /\ p.header = "partial" /\ p.f2 = "C"
  /\ p' = [p EXCEPT !.header = "C"]
Rollback ==
  /\ p.header = "partial" /\ Bug = "undoPartial"
  /\ p' = [p EXCEPT !.undo = TRUE]
Ask ==
  /\ p.f2 = "P" /\ p.refresh = "idle"
  /\ p' = [p EXCEPT !.refresh = "rpc"]
Collect ==
  /\ p.header = "C" /\ ~p.removed
  /\ p' = [p EXCEPT !.removed = TRUE]
Reply ==
  /\ p.refresh = "rpc" /\ p.data
  /\ p' = [p EXCEPT !.refresh = IF p.removed THEN "absent" ELSE "commit"]
Apply ==
  /\ p.refresh \in {"absent","commit"}
  /\ p' = [p EXCEPT !.refresh = "idle",
            !.f2 = IF p.refresh = "absent" /\ (Bug = "staleNegative" \/ @ = "P")
                   THEN "A" ELSE "C"]
Next == Local \/ Crash \/ Retry \/ Ack \/ Rollback \/ Ask \/ Collect \/ Reply \/ Apply
Spec == Init /\ [][Next]_p /\ WF_p(Local) /\ WF_p(Retry) /\ WF_p(Ack)
NoUndo == ~p.undo /\ p.f2 # "A"
KeepEvidence == p.data /\ p.f2 = "P" => p.header = "partial"
Converges == <>(p.header = "C" /\ p.f2 = "C")
=============================================================================

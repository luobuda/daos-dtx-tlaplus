------------------------------- MODULE Boot --------------------------------
EXTENDS Naturals
CONSTANT Bug
VARIABLE b
\* Quick reboot in same map. One formerly ready DTX, one orphan.
Init == b = [pc |-> "index", io |-> "blocked", leader |-> "none", client |-> "none",
             orphan |-> TRUE, ready |-> FALSE, copy |-> "none", net |-> FALSE,
             stopping |-> FALSE, active |-> TRUE, freed |-> FALSE]
Elect ==
  /\ b.pc = "index"
  /\ b' = [b EXCEPT !.pc = IF Bug = "skipScan" THEN "done" ELSE "scan",
            !.leader = IF Bug = "skipDrain" THEN "third" ELSE "drain",
            !.client = IF Bug = "splitElection" THEN "third" ELSE "drain"]
\* first participant DOWN, second DRAIN, third UPIN. Redirect stale client.
Forward ==
  /\ b.client # "none" /\ b.io = "blocked"
  /\ b' = [b EXCEPT !.io = IF b.pc = "done" \/ Bug = "noGate" THEN
                          IF b.ready THEN "fresh" ELSE "stale" ELSE "blocked"]
NetError ==
  /\ b.pc = "scan" /\ ~b.net
  /\ b' = [b EXCEPT !.net = TRUE, !.pc = IF Bug = "skipNet" THEN "done" ELSE @]
Recover ==
  /\ b.pc = "scan"
  /\ b' = [b EXCEPT !.ready = TRUE, !.pc = "orphan"]
Clean ==
  /\ b.pc = "orphan"
  /\ b' = [b EXCEPT !.orphan = (Bug = "skipOrphan"), !.pc = "done"]
Scan ==
  /\ b.copy = "none" /\ ~b.stopping
  /\ b.pc = "done" \/ Bug = "earlyRebuild"
  /\ b' = [b EXCEPT !.copy = IF b.ready /\ ~b.orphan THEN "clean" ELSE "dirty"]
Stop ==
  /\ ~b.stopping /\ b' = [b EXCEPT !.stopping = TRUE]
Exit ==
  /\ b.active /\ (b.stopping \/ b.pc = "done")
  /\ b' = [b EXCEPT !.active = FALSE]
Free ==
  /\ b.stopping /\ (~b.active \/ Bug = "noWait") /\ ~b.freed
  /\ b' = [b EXCEPT !.freed = TRUE]
Next == (b.active /\ (Elect \/ NetError \/ Recover \/ Clean)) \/ Forward \/ Scan \/ Stop \/ Exit \/ Free
Spec == Init /\ [][Next]_b /\ WF_b(Exit) /\ WF_b(Free) /\ WF_b(b.active /\ (Elect \/ Recover \/ Clean))
NoStale == b.io # "stale"
SameLeader == b.client = b.leader
Barrier == b.copy # "dirty"
NoLiveFree == b.freed => ~b.active
Resolved == b.pc = "done" => b.ready /\ ~b.orphan
Finish == <>(b.pc = "done" \/ b.freed)
=============================================================================

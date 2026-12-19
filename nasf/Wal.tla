----------------------------- MODULE Wal -----------------------------------
EXTENDS Naturals
CONSTANT Bug
VARIABLE w
\* A prepares and B (CoS) commits in the same VOS local transaction.
Init == w = [pc |-> "wal", abort |-> FALSE, disk |-> FALSE, cos |-> FALSE,
             prepared |-> FALSE, attached |-> TRUE, freed |-> FALSE]
Interrupt == /\ w.pc \in {"wal","resume"} /\ ~w.abort
             /\ w' = [w EXCEPT !.abort = TRUE]
WalReturn == /\ w.pc = "wal"
             /\ \E ok \in BOOLEAN : w' = [w EXCEPT !.pc = "resume", !.disk = ok]
Sponsor ==
  /\ w.pc = "resume"
  /\ w' = [w EXCEPT !.prepared = w.disk /\ ~(w.abort /\ Bug = "lostPrepared"),
            !.pc = IF w.abort /\ (w.disk \/ Bug = "doubleUndo") THEN "release" ELSE "post"]
ForceRelease ==
  /\ w.pc = "release"
  /\ \E ok \in BOOLEAN :
      w' = [w EXCEPT !.pc = "post", !.freed = TRUE,
             !.attached = (~ok /\ Bug = "dangling")]
Post ==
  /\ w.pc = "post"
  /\ w' = [w EXCEPT !.pc = "done", !.cos = w.disk /\ ~(w.abort /\ Bug = "rollbackCos")]
Next == Interrupt \/ WalReturn \/ Sponsor \/ ForceRelease \/ Post
PreparedBeforeRelease == w.pc = "release" => w.prepared
NoDoubleUndo == w.pc = "release" => w.disk
Detached == w.freed => ~w.attached
CosAgrees == w.pc = "done" => w.cos = w.disk
=============================================================================

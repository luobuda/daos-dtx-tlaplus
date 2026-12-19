------------------------------ MODULE Snapshot ------------------------------
EXTENDS MVCC
CONSTANT Fault
VARIABLE r
Begin == Init /\ r = [after |-> FALSE, epoch |-> 0, bound |-> 0, outcome |-> "idle"]
\* Writer epoch 2, independent reader XID. Cache high=2, second=1
\* on successful publication. No cache eviction.
Published == x.phase \in {"M","C","resync"}
Reader ==
 /\ r.outcome = "idle" /\ x.phase \in {"P","M","C","aborted","run","resync","reindex"}
 /\ UNCHANGED x
 /\ \E e \in 1..3 : \E b \in e..3 :
     LET uncertain == e < 2 /\ b >= 2 /\ Fault # "noBound"
         answer == CASE x.phase \in {"reindex","resync"} -> "retry"
                     [] x.phase = "P" /\ e >= 2 -> IF Fault = "dirty" THEN Fetch ELSE "retry"
                     [] x.phase = "P" /\ uncertain -> "retry"
                     [] Published /\ uncertain -> "restart"
                     [] Published /\ e >= 2 -> x.published
                     [] OTHER -> "foo"
     IN r' = [after |-> Published, epoch |-> e, bound |-> b, outcome |-> answer]
\* Successful reads in this one-key model set the read timestamp.
Conflict == r.outcome = "foo" /\ r.epoch >= 2 /\ Fault # "noReadTS"
WriteStep ==
 /\ UNCHANGED r
 /\ (Issue \/ Abort \/ Mark \/ Commit \/ Crash \/ Recover
     \/ (~Conflict /\ Prepare)
     \/ (Conflict /\ x.phase = "run" /\ Len(x.hist) = 3 /\ x' = [x EXCEPT !.phase = "failed"]))
Step == Reader \/ WriteStep
SnapshotOK == /\ (r.epoch = 1 /\ r.outcome # "idle" => r.outcome \in {"foo","restart","retry"})
              /\ (r.outcome \notin {"retry","restart","idle","foo"} => Published)
              /\ (r.epoch >= 2 /\ Published /\ r.outcome \notin {"retry","restart","idle"}
                  => r.outcome = x.refVal)
BoundOK == r.after /\ r.epoch = 1 /\ r.bound >= 2 /\ r.outcome = "foo"
           => FALSE
=============================================================================

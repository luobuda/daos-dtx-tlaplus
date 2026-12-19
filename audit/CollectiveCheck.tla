------------------------- MODULE CollectiveCheck -------------------------
EXTENDS CheckRules
CONSTANT Policy
VARIABLE q
\* Hint absent. Targets 1,2 participate. 3 is unrelated and beyond GC.
Kinds == {Missing,Prepared,Busy,OldEpoch,2,4}
Init == q \in [replies : [1..2 -> Kinds], left : {{1,2}}, acc : {0},
               state : {"check"}, oid : BOOLEAN, answer : {"pending"}]
Receive ==
 /\ q.left # {}
 /\ \E i \in q.left :
    LET v == q.replies[i]
        old == Policy = "local"
    IN q' = [q EXCEPT !.left = @ \ {i},
              !.acc = IF old THEN ReduceCheck(@,IF v=OldEpoch THEN Missing ELSE v)
                       ELSE Upstream(@,v)]
Report ==
 /\ q.left = {} /\ q.state = "check"
 /\ LET all == {q.replies[1],q.replies[2]}
        noMbs == Prepared \notin all /\ all \cap Evidence = {}
        \* Local force-check scans the entire rank if no MBS can be loaded.
        result == CASE Policy = "local" /\ noMbs ->
                          IF Busy \in all THEN "retry" ELSE "skip"
                    [] Policy # "local" /\ ~q.oid -> "retry"
                    [] OTHER -> Decision(q.acc,TRUE)
    IN q' = [q EXCEPT !.state = "done", !.answer = result]
Next == Receive \/ Report
Expected ==
 LET v == {q.replies[1],q.replies[2]}
 IN CASE v \cap Evidence # {} -> "yes"
      [] Busy \in v -> "retry"
      [] OldEpoch \in v -> "skip"
      [] Missing \in v -> "no"
      [] OTHER -> "yes"
Correct == q.state = "done" /\ q.oid => q.answer = Expected
Foreign == q.state = "done" /\ q.oid /\ q.replies = [i \in 1..2 |-> Missing] => q.answer = "no"
FailClosed == q.state = "done" /\ ~q.oid => q.answer \notin {"yes","no"}
=============================================================================

---------------------------- MODULE Collective -----------------------------
EXTENDS Naturals, FiniteSets
CONSTANT Bug
VARIABLE c
\* Two real participants and an unrelated local shard beyond aggregation.
Kinds == {"none","prepared","old","busy","commit"}
Init == /\ c \in [reply : [1..2 -> Kinds], todo : {{1,2}}, acc : {"empty"},
                  decision : {"poll"}, tick : {FALSE}]
Merge(a,b) ==
  CASE "commit" \in {a,b} -> "commit"
    [] "busy" \in {a,b} /\ Bug # "lostBusy" -> "busy"
    [] "old" \in {a,b} /\ Bug # "oldAsMissing" -> "old"
    [] "none" \in {a,b} -> "none"
    [] OTHER -> "prepared"
Receive ==
  /\ c.decision = "poll"
  /\ \E i \in c.todo : c' = [c EXCEPT !.todo = @ \ {i}, !.acc = Merge(@,c.reply[i])]
Resolve ==
  /\ c.decision = "poll" /\ c.todo = {}
  /\ LET a == IF Bug = "foreign" THEN Merge(c.acc,"old") ELSE c.acc
     IN c' = [c EXCEPT !.decision =
           CASE a = "busy" -> "retry"
             [] a = "old" -> "skip"
             [] a = "none" -> IF Bug = "spin" /\ c.reply[1] = "none" /\ c.reply[2] = "none"
                                THEN "retry" ELSE "abort"
             [] OTHER -> "commit"]
Retry ==
  /\ c.decision = "retry"
  /\ c' = [c EXCEPT !.decision = "poll", !.acc = "empty", !.todo = {1,2},
              !.tick = ~@, !.reply = [i \in 1..2 |-> IF c.reply[i] = "busy" THEN "prepared" ELSE c.reply[i]]]
Next == Receive \/ Resolve \/ Retry
Spec == Init /\ [][Next]_c /\ WF_c(Next)
Evidence == {c.reply[i] : i \in 1..2}
Correct == c.decision \notin {"poll","retry"} =>
    c.decision = CASE "commit" \in Evidence -> "commit"
                  [] "busy" \in Evidence -> "retry"
                  [] "old" \in Evidence -> "skip"
                  [] "none" \in Evidence -> "abort"
                  [] OTHER -> "commit"
Ends == <>(c.decision \notin {"poll","retry"})
=============================================================================

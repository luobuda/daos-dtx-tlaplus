--------------------------- MODULE Maintenance ----------------------------
EXTENDS Naturals, FiniteSets
CONSTANT Bug
VARIABLE m
\* Reindex races aggregation of entries {1,2}; entry 3 is a fresh commit.
Init == m = [disk |-> {1,2}, index |-> {}, count |-> 0,
             closing |-> FALSE, listed |-> 1, worker |-> FALSE, ref |-> FALSE]
Index(i) ==
  /\ i \in (m.disk \ m.index) /\ i # 3
  /\ m' = [m EXCEPT !.index = @ \cup {i}, !.count = @ + 1]
Aggregate(i) ==
  /\ i \in m.disk
  /\ m' = [m EXCEPT !.disk = @ \ {i}, !.index = @ \ {i},
            !.count = IF i \in m.index \/ Bug = "underflow" THEN @ - 1 ELSE @]
Insert ==
  /\ 3 \notin m.disk
  /\ m' = [m EXCEPT !.disk = @ \cup {3}, !.index = @ \cup {3},
            !.count = IF Bug = "yieldCount" THEN @ ELSE @ + 1]
Take ==
  /\ ~m.closing /\ ~m.worker /\ m.listed = 1
  /\ m' = [m EXCEPT !.worker = TRUE, !.listed = 0, !.ref = (Bug # "noRef")]
Close ==
  /\ ~m.closing /\ m' = [m EXCEPT !.closing = TRUE, !.listed = 0]
FlushFailed ==
  /\ m.listed = 0 /\ (~m.closing \/ Bug = "flushStop")
  /\ m' = [m EXCEPT !.listed = 1]
Resume ==
  /\ m.worker
  /\ m' = [m EXCEPT !.worker = FALSE, !.ref = FALSE,
            !.listed = IF m.closing /\ Bug # "requeue" THEN 0
                       ELSE IF Bug = "duplicate" THEN @ + 1 ELSE 1]
Next == (\E i \in 1..3 : Index(i) \/ Aggregate(i)) \/ Insert \/ Take \/ Close \/ FlushFailed \/ Resume
CountMatches == m.count = Cardinality(m.index) /\ m.index \subseteq m.disk
QueueSafe == m.listed <= 1 /\ (m.closing => m.listed = 0)
Lifetime == m.worker /\ m.closing => m.ref
=============================================================================

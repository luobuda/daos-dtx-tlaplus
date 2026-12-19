----------------------------- MODULE EqualEpoch -----------------------------
EXTENDS Naturals, Sequences
CONSTANT Mode
VARIABLE v
\* S,X share bucket 1. D,Y share bucket 2. A read X,D and B read S,Y.
\* A writes Y, B writes X. The four values were initially zero.
Keys == {"S","X","D","Y"}
Tx == {"A","B"}
Owner(k) == IF k \in {"X","D"} THEN "A" ELSE "B"
Bucket(k) == IF k \in {"S","X"} THEN 1 ELSE 2
Target(i) == IF i = "A" THEN "Y" ELSE "X"
Init == v = [positive |-> Keys, neg |-> <<"empty","empty">>, order |-> <<>>,
             accepted |-> {}, rejected |-> {}]
Evict(k) ==
 /\ k \in v.positive /\ Mode # "resident"
 /\ LET b == Bucket(k)
    IN v' = [v EXCEPT !.positive = @ \ {k}, !.order = Append(@,k),
             !.neg[b] = IF @ = "empty" THEN Owner(k)
                        ELSE IF Mode = "multi" /\ @ # Owner(k) THEN "many" ELSE @]
Write(i) ==
 /\ v.positive = {} \/ Mode = "resident"
 /\ i \in Tx \ (v.accepted \cup v.rejected)
 /\ LET k == Target(i)
        hit == IF k \in v.positive THEN Owner(k) ELSE v.neg[Bucket(k)]
        allowed == hit = i
    IN v' = [v EXCEPT !.accepted = IF allowed THEN @ \cup {i} ELSE @,
                      !.rejected = IF allowed THEN @ ELSE @ \cup {i}]
Next == (\E k \in Keys : Evict(k)) \/ (\E i \in Tx : Write(i))
\* If both commit, A-before-B contradicts B reading Y=0 and vice versa.
SerializableIfCommitted == v.accepted # Tx
NoEviction == v.positive # {}
=============================================================================

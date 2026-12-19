---------------------------- MODULE CpdCycle ----------------------------
EXTENDS Naturals, Sequences
CONSTANT Route
VARIABLE s
Replicated == Route \in {"peerHot","peerResident","peerReverse"}
Tx == 1..2
Keys == 1..4
\* A reads X,D and writes Y. B reads S,Y and writes X.
Owner == <<2,1,1,2>>
Target == <<4,2>>
Bucket == IF Route = "distinct" THEN <<1,2,3,4>> ELSE <<1,1,2,2>>
Epoch == <<30, IF Route = "unequal" THEN 29 ELSE 30, 31, 0>>
\* Codes 1,2 are different XIDs, 3 is a later sibling reader, 4 is empty.
Init == s = [pc |-> <<"read","read">>, high |-> 4, pos |-> <<4,4,4,4>>,
             neg |-> <<4,4,4,4>>, seen |-> <<2,2>>, data |-> <<0,0,0,0>>,
             order |-> <<>>, left |-> Keys, phase |-> "seed", n |-> 0,
             peerPos |-> <<4,4,4,4>>, peerNeg |-> <<4,4,4,4>>,
             peerLeft |-> Keys, peerVote |-> <<"pending","pending">>]
Seed ==
 /\ s.phase = "seed"
 /\ s' = [s EXCEPT !.phase = "reads", !.high = IF Route = "cold" THEN 4 ELSE 3]
Read(t) ==
 /\ s.phase = "reads" /\ s.pc[t] = "read"
 /\ s' = [s EXCEPT !.pc[t] = "P1", !.seen[t] = s.data[Target[3-t]]]
\* AKEY reads only update high on shared ancestors. Low remains below both writers.
Tie(u,t) == Epoch[u] = Epoch[t] /\ u # t
Merge(u,t) == IF Epoch[u] < Epoch[t] THEN t ELSE u
Spread(t) ==
 /\ s.pc[t] = "P1"
 /\ s' = [s EXCEPT !.pc[t] = IF Tie(s.high,t) THEN "restart" ELSE "P3",
                   !.high = Merge(@,t),
                   !.pos = [k \in Keys |-> IF Owner[k] = t /\ ~Tie(s.high,t)
                                          THEN t ELSE s.pos[k]]]
\* Four older touches at epoch 20 promote leaves without changing any owner.
Touch ==
 /\ s.pc = <<"P3","P3">> /\ s.left # {}
 /\ \E k \in s.left :
    s' = [s EXCEPT !.left = @ \ {k}, !.order = Append(@,k),
                   !.phase = IF s.left = {k} THEN "pressure" ELSE "touch"]
Evict ==
 /\ s.phase = "pressure" /\ s.n < 4 /\ Route # "resident"
 /\ LET k == s.order[s.n+1]
    IN s' = [s EXCEPT !.neg[Bucket[k]] = Merge(@,s.pos[k]), !.pos[k] = 4, !.n = @+1]
Resume ==
 /\ s.phase = "pressure"
 /\ Route = "resident" \/ s.n = 4 \/ Route = "prefix"
 /\ s' = [s EXCEPT !.phase = IF Replicated THEN "peer" ELSE "resume",
                   !.peerPos = IF Replicated THEN Owner ELSE @]
\* Both P1 sets have also been registered on a healthy second replica.
\* It can have a different LRU order. No writes precede these evictions.
PeerEvict ==
 /\ s.phase = "peer" /\ s.peerLeft # {} /\ Route # "peerResident"
 /\ \E k \in s.peerLeft :
    /\ Route # "peerReverse" \/ (\A j \in s.peerLeft : k >= j)
    /\ s' = [s EXCEPT !.peerLeft = @ \ {k},
                      !.peerNeg[Bucket[k]] = Merge(@,s.peerPos[k]), !.peerPos[k] = 4]
PeerReady ==
 /\ s.phase = "peer" /\ (s.peerLeft = {} \/ Route = "peerResident")
 /\ s' = [s EXCEPT !.phase = "resume"]
Leaf(k) == IF s.pos[k] = 4 THEN s.neg[Bucket[k]] ELSE s.pos[k]
Validate(t) ==
 /\ s.phase = "resume" /\ s.pc[t] = "P3"
 /\ \E valid \in BOOLEAN :
    LET repeatFails == Route = "replay" /\ \E k \in Keys : Owner[k] = t /\ Tie(Leaf(k),t)
    IN s' = [s EXCEPT !.pc[t] = IF valid /\ ~repeatFails THEN "P5" ELSE "restart"]
Blocks(u,t) == Epoch[u] > Epoch[t] \/ Tie(u,t)
Update(t) ==
 /\ s.pc[t] = "P5"
 /\ LET k == Target[t]
        conflict == Blocks(Leaf(k),t) \/ Blocks(s.neg[Bucket[k]],t)
    IN s' = [s EXCEPT !.pc[t] = IF conflict THEN "restart" ELSE "prepared"]
PeerUpdate(t) ==
 /\ Replicated /\ s.phase = "resume" /\ s.peerVote[t] = "pending"
 /\ LET k == Target[t]
        block == Blocks(s.peerPos[k],t) \/ Blocks(s.peerNeg[Bucket[k]],t)
    IN s' = [s EXCEPT !.peerVote[t] = IF block THEN "restart" ELSE "prepared"]
Votes(t) ==
 /\ ~Replicated \/ s.peerVote[t] # "pending"
 /\ s.pc[t] = "prepared"
 /\ \E ok \in BOOLEAN : s' = [s EXCEPT !.pc[t] = IF ok /\ s.peerVote[t] # "restart" THEN "M" ELSE "abort"]
Commit(t) ==
 /\ s.pc[t] = "M"
 /\ s' = [s EXCEPT !.pc[t] = "C", !.data[Target[t]] = t]
Next == PeerReady \/ PeerEvict \/ Seed \/ Touch \/ Evict \/ Resume
     \/ \E t \in Tx : PeerUpdate(t) \/ Read(t) \/ Spread(t) \/ Validate(t) \/ Update(t) \/ Votes(t) \/ Commit(t)
Spec == Init /\ [][Next]_s
Both == s.pc = <<"C","C">>
\* In any serial order the second reader must see the first writer.
Serializable == Both => \E first \in Tx : s.seen[3-first] = first
Published == \A t \in Tx : (s.pc[t] = "C") <=> (s.data[Target[t]] = t)
Earlier(x,y) == \E i,j \in 1..4 : i < j /\ s.order[i] = x /\ s.order[j] = y
OrderCheck ==
  s.phase = "resume" =>
    ((\A t \in Tx : ~Blocks(Leaf(Target[t]),t)) <=> (Earlier(1,2) /\ Earlier(3,4)))
NoPeerVeto == ~(s.peerVote = <<"restart","restart">> /\ s.pc = <<"abort","abort">>)
VoteSafety == Replicated => \A t \in Tx : s.pc[t] \in {"M","C"} => s.peerVote[t] = "prepared"
NoSingleCommit == "C" \notin {s.pc[1],s.pc[2]}
NoLostOwner == \A k \in Keys : s.phase # "resume" \/ Blocks(Leaf(k),3-Owner[k])
=============================================================================

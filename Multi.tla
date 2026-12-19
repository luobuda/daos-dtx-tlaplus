---------------------------- MODULE Multi ----------------------------
EXTENDS Naturals, Sequences, FiniteSets
CONSTANTS N, Width, Capacity, Buckets, Pattern, Fault
VARIABLE s
T == 1..N
K == 1..Width
B == 1..Buckets
Bucket(k) == 1 + ((k-1) % Buckets)
Max(a,b) == IF a>b THEN a ELSE b
Latest(A) == IF A = {} THEN 0 ELSE CHOOSE i \in A : \A j \in A : j <= i
\* Transaction index is its unique serialization epoch. Payload = writer ID.
Choices(d) == IF Pattern = "any" THEN [T -> K] ELSE {[i \in T |-> 1+((i+d-1)%Width)]}
Init == s \in [pc : [T -> {"new"}], rd : Choices(0), wr : Choices(1),
            saw : [T -> {0}], q : {<<>>}, pos : [K -> {0}], neg : [B -> {0}]]
Committed == {i \in T : s.pc[i] = "C"}
Writers(A,k) == {i \in A : s.wr[i] = k}
At(k,i) == Latest({j \in Writers(Committed,k): j < i})
Resident(k) == k \in {s.q[i] : i \in DOMAIN s.q}
\* Hit promotes to MRU. On a miss, write back BEFORE loading the new key.
Touch(k) ==
 LET full == ~Resident(k) /\ Len(s.q) = Capacity
     v == IF full THEN Head(s.q) ELSE k
     b == Bucket(v)
     neg == IF full /\ Fault # "drop" THEN [s.neg EXCEPT ![b] = Max(@,s.pos[v])] ELSE s.neg
     base == IF full THEN [s.pos EXCEPT ![v] = 0] ELSE s.pos
     pos == IF Resident(k) THEN base ELSE [base EXCEPT ![k] = neg[Bucket(k)]]
     q == Append(SelectSeq(s.q,LAMBDA j : j # v),k)
 IN [s EXCEPT !.q = q, !.pos = pos, !.neg = neg]
Read(i) ==
 /\ s.pc[i] = "new"
 /\ LET k == s.rd[i]
        a == Touch(k)
    IN /\ ~(\E j \in T : j < i /\ s.wr[j] = k /\ s.pc[j] = "P") \/ Fault = "skipWait"
       /\ s' = [a EXCEPT !.pc[i] = "read", !.saw[i] = At(k,i), !.pos[k] = Max(@,i)]
Prepare(i) ==
 /\ s.pc[i] = "read"
 /\ LET k == s.wr[i]
        a == Touch(k)
        conflict == Max(a.pos[k],a.neg[Bucket(k)]) > i
    IN s' = [a EXCEPT !.pc[i] = IF conflict /\ Fault # "skipTS" THEN "abort" ELSE "P"]
Finish(i) ==
 /\ s.pc[i] = "P"
 /\ \E result \in {"C","abort"} : s' = [s EXCEPT !.pc[i] = result]
Next == \E i \in T : Read(i) \/ Prepare(i) \/ Finish(i)
\* Independent oracle: replay all permutations of successful transactions.
\* Last writer per key must also agree with the final materialized state.
RECURSIVE Replay(_,_)
Replay(left,db) ==
 IF left = {} THEN \A k \in K : db[k] = Latest(Writers(Committed,k))
 ELSE \E i \in left : db[s.rd[i]] = s.saw[i] /\
                      Replay(left \ {i},[db EXCEPT ![s.wr[i]] = i])
Done == \A i \in T : s.pc[i] \in {"C","abort"}
Serializable == Done => Replay(Committed,[k \in K |-> 0])
EpochOrder == \A i \in Committed : s.saw[i] = At(s.rd[i],i)
ReadFence == \A i \in T : s.pc[i] # "new" =>
  Max(s.pos[s.rd[i]],s.neg[Bucket(s.rd[i])]) >= i
NoOverlap == ~(\A i \in T : s.pc[i] = "read")
NoFullCommit == Committed # T
==========================================================================

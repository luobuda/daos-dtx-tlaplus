------------------------------ MODULE Cluster ------------------------------
EXTENDS CheckRules
CONSTANT Bug
VARIABLE s

T == 1..3
Ready == {"M","Partial","C","GC"}
Live == T \ s.down
L == IF 1 \in Live THEN 1 ELSE 2
V == L
F == Live \ {L}
Has(t) == s.st[t] \in Ready
Proof == \E t \in Live : Has(t)
AllPrepared == \A t \in Live : s.st[t] = "P" \/ Has(t)
Groups == {{1,2},{1,3}}
Enough == \A g \in Groups : g \cap Live # {}
Init == s = [st |-> [i \in T |-> "N"], down |-> {}, owner |-> "run",
             ack |-> FALSE, replies |-> {}, old |-> {}, fence |-> {}, rs |-> "idle",
             ref |-> "idle", reqVer |-> 0, orphan |-> FALSE, updated |-> {}, seen |-> {}, lostM |-> FALSE]
\* N absent, W first local CPD op staged, P both prepared, B abort in flight,
\* A removed, M committable, Partial durable partial commit, C committed, GC aggregated.
Stage(t) ==
  /\ s.owner \in {"run","resend"} /\ t \in Live
  /\ s.st[t] \in {"N","W"}
  /\ s' = [s EXCEPT !.updated = IF L = 2 THEN @ \cup {t} ELSE @,
                  !.st[t] = IF @ = "N" THEN "W" ELSE "P"]
Again ==
  /\ s.owner = "run"
  /\ s' = [s EXCEPT !.owner = "yield"]
Resend ==
  /\ s.owner = "yield" \/ (s.down = {1} /\ s.owner = "gone" /\ s.st[2] = "P"
                           /\ s.rs \notin {"abort","local"} /\ s.st[3] \notin {"A","B"})
  /\ s' = [s EXCEPT !.owner = "resend", !.replies = {}, !.updated = IF L = 2 THEN {2} ELSE {}]
RefreshMbs ==
  /\ s.owner = "resend" /\ L = 2 /\ 3 \notin s.updated /\ s.st[3] = "P"
  /\ s' = [s EXCEPT !.updated = @ \cup {3}]
PreparedReply(t) ==
  /\ s.owner \in {"run","resend"} /\ t \in F /\ t \notin s.replies
  /\ s.st[t] = "P" \/ Has(t)
  /\ (L = 1 \/ 3 \in s.updated \/ Has(3) \/ Bug = "unchangedMbs")
  /\ s' = [s EXCEPT !.replies = @ \cup {t}]
CanEnd ==
  /\ s.owner \in {"run","resend"} /\ (s.replies = F \/ Bug = "earlyAck") /\ Enough
  /\ s.st[L] = "P" /\ s.rs # "abort"
Success ==
  /\ CanEnd
  /\ s' = [s EXCEPT !.st[L] = "M", !.owner = "reply", !.replies = {}]
\* Ordinary asynchronous CPD, allocation failure before mark_committable.
CosFailure ==
  /\ CanEnd /\ L = 1 /\ s.owner = "run"
  /\ s' = [s EXCEPT !.owner = "reply", !.replies = {}]
Ack ==
  /\ s.owner = "reply"
  /\ s' = [s EXCEPT !.owner = "ok", !.ack = TRUE]
\* Same-map engine restart. Model the initial scan separately from exclusion.
Reopen ==
  /\ L = 1 /\ s.owner \in {"ok","reply"}
  /\ s' = [s EXCEPT !.owner = "scan", !.lostM = s.st[1] = "M", !.st[1] = IF @ = "M" THEN "P" ELSE @,
           !.reqVer = IF s.ref = "rpc" THEN 0 ELSE @,
           !.ref = IF @ = "rpc" THEN "idle" ELSE @]
Scan ==
  /\ s.owner = "scan" /\ L = 1 /\ AllPrepared
  /\ s' = [s EXCEPT !.owner = "recovered", !.st[1] = IF @ = "P" THEN "M" ELSE @]
\* Timeout or failure after DER_AGAIN. A send may outlive its RPC timeout.
FailCPD ==
  /\ s.owner \in {"run","resend"} /\ L = 1
  /\ s' = [s EXCEPT !.owner = "aborting", !.replies = {}, !.old = {2,3}]
Abortable(t,v) ==
  /\ s.st[t] \in {"W","P"}
  /\ (v = 2 \/ (t \notin s.updated /\ (t \notin s.fence \/ Bug = "noFence")))
OldRPC(t) ==
  /\ t \in s.old
  /\ s' = [s EXCEPT !.old = @ \ {t},
           !.st[t] = IF t \in Live /\ Abortable(t,1) THEN "B" ELSE @]
TimeoutRPC(t) ==
  /\ t \in s.old /\ s' = [s EXCEPT !.old = @ \ {t}]
LocalAbort ==
  /\ s.owner = "aborting" \* Remaining RPCs timed out, but can still arrive.
  /\ s' = [s EXCEPT !.owner = "failed", !.st[1] = "A"]
FinishAbort(t) ==
  /\ t \in Live /\ s.st[t] = "B"
  /\ s' = [s EXCEPT !.st[t] = "A"]
\* Exclusion stops the old ULT, but not messages already sent.
Crash ==
  /\ L = 1
  /\ s' = [s EXCEPT !.down = {1}, !.replies = {}, !.reqVer = IF s.ref = "rpc" THEN 0 ELSE @,
           !.ref = IF @ = "rpc" THEN "idle" ELSE @, !.owner = "gone",
           !.st[1] = IF @ = "W" THEN "N" ELSE @]
LatePrepare(t) ==
  /\ L = 2 /\ t \in Live /\ s.st[t] = "W"
  /\ \E st \in {"P","N"} : s' = [s EXCEPT !.st[t] = st]
LoseGroup ==
  /\ s.down = {1} /\ s.rs = "idle" /\ s.owner = "gone"
  /\ s' = [s EXCEPT !.down = {1,3}]
\* New leader's local check, peer check, local revalidation are distinct.
Start ==
  /\ L = 2 /\ s.rs = "idle" /\ s.st[2] = "P" /\ s.owner # "resend"
  /\ s' = [s EXCEPT !.rs = "check", !.fence = @ \cup {2}]
Check ==
  /\ s.rs = "check"
  /\ LET reply == CASE F = {} -> Prepared
                       [] Has(3) -> 2
                       [] s.st[3] = "P" -> Prepared
                       [] s.st[3] \in {"N","A"} -> Missing
                       [] OTHER -> Busy
         action == Decision(ReduceCheck(0,reply),Enough)
     IN s' = [s EXCEPT !.fence = IF s.st[3] = "P" THEN @ \cup F ELSE @,
                       !.rs = IF action \in {"retry","skip"} THEN "idle" ELSE action]
CheckTimeout ==
  /\ s.rs = "check" /\ s' = [s EXCEPT !.rs = "idle"]
Recheck ==
  /\ s.rs \in {"yes","no","corrupt"}
  /\ LET valid == s.st[2] = "P" /\ s.owner # "resend"
         act == IF valid \/ (Bug = "skipRecheck" /\ s.rs = "no")
                THEN s.rs ELSE "skip"
     IN s' = [s EXCEPT !.rs = IF act = "no" THEN "abort" ELSE "idle",
              !.st[2] = CASE act = "yes" -> "M" [] act = "corrupt" -> "X"
                         [] OTHER -> @]
ResyncAbort ==
  /\ s.rs = "abort"
  /\ s' = [s EXCEPT !.rs = "local", !.st[3] = IF Abortable(3,2) THEN "B" ELSE @]
ResyncLocal ==
  /\ s.rs = "local"
  /\ s' = [s EXCEPT !.rs = "done", !.st[2] = IF Abortable(2,2) THEN "B" ELSE @]
\* Remote commit may succeed before the leader persists PARTIAL_COMMITTED.
Commit(t) ==
  /\ t \in F /\ Has(L) /\ s.st[t] = "P"
  /\ s' = [s EXCEPT !.st[t] = "C"]
Partial ==
  /\ \E t \in F : Has(t)
  /\ s.st[L] = "M" /\ \E t \in F : s.st[t] = "P"
  /\ s' = [s EXCEPT !.st[L] = "Partial"]
LocalCommit ==
  /\ s.st[L] \in {"M","Partial"} /\ \A t \in F : Has(t)
  /\ s' = [s EXCEPT !.st[L] = "C"]
\* One outstanding refresh by target 3, including delayed replies across failover.
Ask ==
  /\ s.ref = "idle" /\ 3 \in F /\ s.st[3] = "P"
  /\ s' = [s EXCEPT !.ref = "rpc", !.reqVer = V]
Reply ==
  /\ s.ref = "rpc" /\ 3 \in F
  /\ s' = [s EXCEPT !.ref =
        CASE L = 2 /\ s.st[2] = "GC" /\ Bug # "noUncertain" -> "uncertain"
          [] s.st[L] \in {"A","GC"} \/ (L = 2 /\ s.st[2] = "N") -> IF s.reqVer = 1 THEN "old" ELSE "new"
          [] Has(L) -> "commit"
          [] OTHER -> "wait"]
Apply ==
  /\ s.ref \in {"old","new","commit","wait","uncertain"} /\ 3 \in F
  /\ s' = [s EXCEPT !.ref = "idle", !.reqVer = 0,
       !.orphan = @ \/ (s.ref = "uncertain" /\ s.st[3] = "P"), !.st[3] =
       CASE s.ref = "commit" /\ @ = "P" -> "C"
         [] s.ref \in {"old","new"} /\ (Abortable(3,IF s.ref = "old" THEN 1 ELSE 2) \/ Bug = "blindRefresh") -> "B"
         [] OTHER -> @]
Aggregate ==
  /\ s.st[L] = "C" /\ s' = [s EXCEPT !.st[L] = "GC"]
Observe(t) ==
  /\ t \in Live /\ Has(t) /\ t \notin s.seen
  /\ s' = [s EXCEPT !.seen = @ \cup {t}]
Extra == CosFailure \/ Ack \/ Reopen \/ Scan \/ LatePrepare(2) \/ LatePrepare(3)
Next == Extra \/ RefreshMbs \/ Again \/ Resend \/ Success \/ FailCPD \/ LocalAbort \/ Crash \/ LoseGroup
        \/ Start \/ Check \/ CheckTimeout \/ Recheck \/ ResyncAbort \/ ResyncLocal
        \/ Partial \/ LocalCommit \/ Ask \/ Reply \/ Apply \/ Aggregate
        \/ \E t \in T : Stage(t) \/ PreparedReply(t) \/ OldRPC(t) \/ TimeoutRPC(t) \/ FinishAbort(t)
                         \/ Commit(t) \/ Observe(t)
Agreement == Proof => AllPrepared
AckStable == s.ack => \A t \in Live : s.st[t] \in Ready \cup {"P","X"}
Monotone == \A t \in s.seen : Has(t) \/ (s.lostM /\ t = 1 /\ s.st[t] = "P")
CorruptOnlyOnLoss == s.st[2] = "X" => ~Enough

\* Stable communication suffix after success. No further exclusion, aggregation
\* or new IO. One pending failure may already have occurred before entry.
RecoverOOM == Bug # "noRescan" /\ s.ack /\ L = 1 /\ s.st[1] = "P" /\ Reopen
Drain == RecoverOOM \/ Scan \/ Ack \/ PreparedReply(3) \/ Success \/ RefreshMbs \/ Start \/ Check \/ Recheck \/ LocalCommit \/ Commit(2) \/ Commit(3)
         \/ Ask \/ Reply \/ Apply
Settled == \A t \in Live : s.st[t] \in {"C","GC"}
\* Negated coverage goals: TLC must produce a witness for each.
OrphanSafe == s.orphan => s.st[3] \in {"P","C"}
PartialEvidence == s.st[1] = "Partial" => \E t \in {2,3} : Has(t)
NoOOM == ~(L = 1 /\ s.ack /\ s.owner = "ok" /\ s.st[1] = "P")
NoLostReply == ~(s.owner = "scan" /\ s.lostM /\ ~s.ack /\ s.st[1] = "P")
NoOldRefresh == ~(s.ref = "old" /\ s.reqVer = 1 /\ L = 2 /\ 3 \in s.fence)
NoOrphan == ~s.orphan
NoLatePrepare == ~(L = 2 /\ s.st[3] = "W")
NoCorrupt == s.st[2] # "X"
NoPartialRefresh == ~(s.st[L] = "Partial" /\ s.ref = "commit")
NoStaleAbort == ~(s.rs = "yes" /\ 3 \in s.old /\ 3 \in s.fence)
NoLateResend == ~(s.rs = "no" /\ s.owner = "ok")
NoLostAckLeader == ~(s.ack /\ L = 2 /\ s.rs = "yes" /\ s.st[2] = "P")
NoRefreshAbort == ~(s.ref = "new" /\ s.st[3] = "P")
NoLateRPC == ~(s.owner = "failed" /\ 3 \in s.old /\ s.st[3] = "P")
=============================================================================

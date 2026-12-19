---------------------------- MODULE Authority ----------------------------
EXTENDS Naturals
CONSTANT Route
VARIABLE s
\* A times out, its ABORT to B is lost. B,C have persistent P with epoch 30.
Rejoin == Route \in {"rejoin","barrier","late","lost","recheck","noBoot"}
Init == s = [service |-> 1, local |-> 1, wire |-> "none", boot |-> FALSE,
             b |-> "P", c |-> "P", known |-> 0, vote |-> "none",
             deadline |-> "open", oldMap |-> FALSE, renewed |-> FALSE]
Timeout ==
 /\ s.wire = "none"
 /\ s' = [s EXCEPT !.wire = "transit", !.oldMap = Route = "oldPublication"]
Exclude ==
 /\ s.service = 1 /\ s.wire # "none"
 /\ s' = [s EXCEPT !.service = 2]
Install ==
 /\ s.local < s.service /\ s.local # 0
 /\ s' = [s EXCEPT !.local = s.service]
\* B sends version 2. DCI_RESYNC_FOLLOWER raises the volatile fence before reply.
Check ==
 /\ s.service = 2 /\ s.vote = "none" /\ s.b = "P"
 /\ s' = [s EXCEPT !.vote = s.c, !.known = IF s.c = "P" THEN 2 ELSE @]
Reboot ==
 /\ s.vote = "P" /\ ~s.boot /\ Route # "noBoot" /\ s.service = 2
 /\ s' = [s EXCEPT !.boot = TRUE, !.local = 0, !.known = 0,
           !.wire = IF s.wire = "decoded" \/ Route = "lost" THEN "dropped" ELSE @,
           !.deadline = IF Route = "late" THEN "expired" ELSE @]
\* After restart a null map requires a successful refresh before dispatch.
Fetch ==
 /\ s.local = 0
 /\ s' = [s EXCEPT !.local = s.service]
\* Conditional input only. A delayed map from a prior incarnation can be installed.
PublishOld ==
 /\ s.local = 0 /\ s.oldMap
 /\ s' = [s EXCEPT !.local = 1, !.oldMap = FALSE]
Readmit ==
 /\ Rejoin /\ s.service = 2 /\ s.vote = "P"
 /\ Route # "barrier" \/ s.c = "C"
 /\ s' = [s EXCEPT !.service = 3]
RefreshFence ==
 /\ s.local = 3 /\ s.c = "P" /\ ~s.renewed
 /\ s' = [s EXCEPT !.known = 3, !.renewed = TRUE]
Expire ==
 /\ s.deadline = "open"
 /\ s' = [s EXCEPT !.deadline = "expired"]
Decode ==
 /\ s.wire = "transit"
 /\ s' = [s EXCEPT !.wire = IF s.deadline = "open" THEN "decoded" ELSE "timeout"]
AbortRPC ==
 /\ s.wire = "decoded" /\ s.local # 0
 /\ Route # "recheck" \/ s.local # 3 \/ s.renewed
 /\ LET eligible == s.local = 1 \/ s.local = 3
        \* Matching epoch and persistent entry version 1. No abort after C.
        result == CASE ~eligible -> "excluded"
                    [] s.c # "P" -> "decided"
                    [] s.known > 1 -> "fenced"
                    [] OTHER -> "accepted"
    IN s' = [s EXCEPT !.wire = result, !.c = IF result = "accepted" THEN "A" ELSE @]
\* The second check is local to B. It does not poll C again.
LocalCheck ==
 /\ s.vote # "none" /\ s.b = "P"
 /\ s' = [s EXCEPT !.b = IF s.vote = "P" THEN "M" ELSE "A"]
SendCommit ==
 /\ s.b = "M" /\ s.c = "P" /\ s.local # 0
 /\ s' = [s EXCEPT !.c = "C", !.b = "C"]
Next == Timeout \/ Exclude \/ Install \/ Check \/ Reboot \/ Fetch \/ PublishOld
     \/ Readmit \/ RefreshFence \/ Expire \/ Decode \/ AbortRPC \/ LocalCheck \/ SendCommit
Spec == Init /\ [][Next]_s
Agreement == ~(s.b \in {"M","C"} /\ s.c = "A")
NoExcluded == s.wire # "excluded"
NoFence == s.wire # "fenced"
NoTimeout == ~(s.boot /\ s.wire = "timeout" /\ s.deadline = "expired")
NoRecovery == ~(s.boot /\ s.b = "C" /\ s.c = "C")
NoAbort == s.wire # "accepted"
=============================================================================

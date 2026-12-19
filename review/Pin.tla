----------------------------- MODULE Pin -----------------------------
EXTENDS Naturals
CONSTANT Route
VARIABLE s
\* A prepared entry on an evictable target with release work.
\* "timeout" follows the original follower. Other routes follow the leader.
Follower == Route = "timeout"
Init == s = [entry |-> "P", owner |-> Follower, attached |-> Follower,
             task |-> "idle", reserve |-> FALSE, need |-> FALSE,
             pin |-> FALSE, ack |-> FALSE, during |-> FALSE, rc |-> "none"]
Acquire ==
 /\ ~s.attached /\ s.entry = "P" /\ ~s.pin /\ ~s.reserve
 /\ s' = [s EXCEPT !.owner = TRUE, !.attached = TRUE]
\* RESYNC_LEADER checks before the query. Negative refresh can already be in flight.
Query ==
 /\ s.task = "idle" /\ s.entry = "P"
 /\ Route # "resync" \/ ~s.owner
 /\ s' = [s EXCEPT !.task = "waiting"]
\* Model NONEXIST as the remote reply. A concurrent local change is possible.
Recheck ==
 /\ s.task = "waiting" /\ Route \in {"resync","refresh"}
 /\ LET allow == s.entry = "P" /\ ~s.owner /\ ~s.pin
    IN s' = [s EXCEPT !.task = IF ~allow THEN "skip"
                               ELSE IF Route = "resync" THEN "remoteAbort" ELSE "pin",
                       !.reserve = allow /\ Route = "resync",
                       !.pin = allow /\ Route = "refresh"]
RemoteDone ==
 /\ s.task = "remoteAbort"
 /\ s' = [s EXCEPT !.task = "pin", !.pin = TRUE, !.reserve = FALSE]
\* A matching ABORT from the original leader is valid on its follower.
\* At a new leader, the old sender is excluded. "dual" tests a separate
\* environment where a competing sender passes both sender and version checks.
Incoming ==
 /\ s.task = "waiting" /\ Route \in {"timeout","excluded","dual"}
 /\ LET accept == Route # "excluded" /\ s.entry = "P"
    IN s' = [s EXCEPT !.task = IF accept THEN "pin" ELSE "skip",
                       !.pin = accept, !.need = accept /\ s.owner]
\* vos_dtx_status checks prepared before aborting. No intervening yield
\* is assumed between successful leader validation and marking M.
End ==
 /\ s.owner
 /\ LET status == IF s.need /\ s.entry = "A" THEN "retry" ELSE "ok"
        decide == status = "ok" /\ ~Follower
    IN s' = [s EXCEPT !.owner = FALSE, !.need = FALSE, !.rc = status,
             !.ack = decide, !.entry = IF decide THEN "M" ELSE @,
             !.during = s.pin]
Release ==
 /\ s.pin
 /\ \E ok \in BOOLEAN :
    s' = [s EXCEPT !.entry = IF ok THEN "A" ELSE @, !.pin = FALSE,
                   !.task = IF ok THEN "aborted" ELSE "failed"]
Next == Acquire \/ Query \/ Recheck \/ RemoteDone \/ Incoming \/ End \/ Release
Spec == Init /\ [][Next]_s
Safe == s.ack => s.entry # "A" /\ ~s.pin
NoBadAck == ~(s.ack /\ s.entry = "A")
Reserved == s.reserve => ~s.owner
NoOverlap == ~s.during
NoReject == ~(s.task = "skip" /\ s.owner)
NoAbort == s.task # "aborted"
NoSuccess == ~s.ack
NoRetry == s.rc # "retry"
=============================================================================

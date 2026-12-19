---------------------------- MODULE Dispatch -------------------------------
EXTENDS Naturals
CONSTANT Bug
VARIABLE d
\* Sender and caller share one completion obligation. The target is
\* pre-created before dispatch, and must not be re-executed during yield.
Init == d = [phase |-> "active", signals |-> 0, starts |-> 1, copies |-> 0,
             backend |-> "idle", reserved |-> FALSE, retry |-> FALSE]
SendError ==
  /\ d.phase = "active"
  /\ d' = [d EXCEPT !.phase = "error", !.signals = 1]
Caller ==
  /\ d.phase = "error"
  /\ d' = [d EXCEPT !.phase = "stop", !.signals = IF Bug = "doubleSignal" THEN 2 ELSE @]
Resend ==
  /\ d.phase = "active" /\ ~d.retry
  /\ d' = [d EXCEPT !.retry = TRUE, !.starts = IF Bug = "secondOwner" THEN 2 ELSE @]
Dispatch ==
  /\ d.phase = "active"
  /\ d' = [d EXCEPT !.phase = "sent", !.signals = 1,
            !.copies = IF Bug = "duplicateId" THEN 2 ELSE 1, !.backend = "active"]
Exhaust ==
  /\ d.backend = "active" /\ ~d.reserved
  /\ d' = [d EXCEPT !.backend = "aborted"]
Recover ==
  /\ d.backend = "aborted"
  /\ d' = [d EXCEPT !.reserved = TRUE,
            !.backend = IF Bug = "invalidTx" THEN "reused" ELSE "active"]
Finish ==
  /\ d.backend = "active"
  /\ d' = [d EXCEPT !.phase = "stop", !.backend = "committed"]
Next == SendError \/ Caller \/ Resend \/ Dispatch \/ Exhaust \/ Recover \/ Finish
Spec == Init /\ [][Next]_d /\ WF_d(Next)
SingleSignal == d.signals <= 1
SingleOwner == d.starts = 1
SingleCopy == d.copies <= 1
ValidTx == d.backend # "reused"
Returns == <>(d.phase = "stop")
=============================================================================

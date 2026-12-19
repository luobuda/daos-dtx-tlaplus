---------------------------- MODULE Resend ----------------------------
EXTENDS Naturals
CONSTANT Route
VARIABLE s
\* Regular CPD. A,B,C have a prepared entry at epoch 30. Keep the XID.
Old == <<"A","B","C">>
Candidate == IF Route = "excluded" THEN "B" ELSE "A"
Init == s = [pc |-> "retry", map |-> 1, epoch |-> 30, restarted |-> FALSE,
             payload |-> Old, durable |-> 1, fence |-> 0, abort |-> "idle"]
Observe ==
 /\ s.pc = "retry"
 /\ s' = [s EXCEPT !.map = IF Route = "stable" THEN 1 ELSE 2, !.pc = "trigger"]
Trigger ==
 /\ s.pc = "trigger"
 /\ s' = [s EXCEPT !.pc = IF s.map # 1 THEN "restart" ELSE "send"]
Restart ==
 /\ s.pc = "restart"
 /\ s' = [s EXCEPT !.epoch = 0, !.restarted = TRUE, !.pc = "choose"]
Choose ==
 /\ s.pc = "choose"
 /\ \E e \in 29..31 :
    s' = [s EXCEPT !.epoch = e, !.pc = "send",
                   !.payload = IF Candidate = "B" THEN <<"B","C">> ELSE Old]
Server ==
 /\ s.pc = "send"
 /\ s' = [s EXCEPT !.pc = CASE s.epoch > 30 -> "inprogress"
                           [] s.epoch < 30 -> "retryTX"
                           [] s.payload[1] # Candidate -> "redirect"
                           [] OTHER -> "prepared"]
\* At C, successful refresh of changed bytes updates the durable version.
RefreshMbs ==
 /\ s.pc = "prepared"
 /\ s' = [s EXCEPT !.pc = "handled",
        !.durable = IF s.map > @ /\ s.payload # Old THEN s.map ELSE @]
Check ==
 /\ s.map = 2 /\ s.fence = 0 /\ s.abort = "idle"
 /\ s' = [s EXCEPT !.fence = 2]
\* A version-1 RPC, if present, addresses C's original epoch. No assumption
\* that an A still serving as leader has a competing decision for the same attempt.
OldRequest ==
 /\ s.pc = "handled" /\ s.abort = "idle"
 /\ s' = [s EXCEPT !.abort = CASE Candidate # "A" -> "excluded"
                              [] s.durable > 1 -> "version"
                              [] s.fence > 1 -> "fenced"
                              [] OTHER -> "passesGuards"]
Next == Observe \/ Trigger \/ Restart \/ Choose \/ Server \/ RefreshMbs \/ Check \/ OldRequest
Spec == Init /\ [][Next]_s
MapGuard == (s.map = 2 /\ s.pc = "send") => s.restarted
EpochGuard == s.pc = "handled" => s.epoch = 30
SwitchGuard == (s.pc = "handled" /\ s.payload[1] # Old[1]) => s.durable = 2
NoOldAuthority == s.abort = "passesGuards" => Candidate = "A" /\ s.fence = 0
NoSkip == ~(s.pc = "handled" /\ s.map = 2 /\ s.durable = 1)
NoMismatch == s.pc # "inprogress"
NoSwitch == ~(s.pc = "handled" /\ s.payload[1] = "B")
NeverPass == s.abort # "passesGuards"
=============================================================================

---------------------------- MODULE BioReuse ----------------------------
EXTENDS Naturals
CONSTANT Policy
VARIABLE s
\* One VEA block. A aborts after post_async; B is an independent update.
Init == s=[a |-> "post", io |-> TRUE, block |-> "A", disk |-> "old",
           ack |-> FALSE, waitError |-> FALSE]
Abort == /\ s.a="post" /\ s'=[s EXCEPT !.a="cancel"]
WaitError == /\ s.a="cancel" /\ s.io /\ ~s.waitError
             /\ s'=[s EXCEPT !.waitError=TRUE]
Land == /\ s.io /\ s'=[s EXCEPT !.io=FALSE, !.disk="A"]
Cancel == /\ s.a="cancel"
          /\ ~s.io \/ Policy="pre19822" \/ (s.waitError /\ Policy="skipPoll")
          /\ s'=[s EXCEPT !.block="free", !.a="end"]
Reserve == /\ s.block="free" /\ s'=[s EXCEPT !.block="B"]
Commit == /\ s.block="B" /\ ~s.ack /\ s'=[s EXCEPT !.disk="B", !.ack=TRUE]
Next == Abort \/ WaitError \/ Land \/ Cancel \/ Reserve \/ Commit
AckDurable == s.ack => s.disk="B"
SafeReuse == s.block # "A" => ~s.io
NoRetry == ~(s.waitError /\ s.ack)
=============================================================================

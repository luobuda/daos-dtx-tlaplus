--------------------------- MODULE RestartPacking ---------------------------
EXTENDS Naturals
CONSTANT Policy
VARIABLE s
\* dtx_46. Two consecutive write slots, reads grow in the other direction.
\* Only the count in slot 1 is observed; PUNCH_DKEY does not assign it.
Init == s=[pc |-> "lookup", exists |-> FALSE, nr |-> <<0,0>>, writes |-> 0,
           op |-> "-", turn |-> 1, sent |-> 0, external |-> FALSE]
Lookup ==
 /\ s.pc="lookup"
 /\ s'=[s EXCEPT !.pc=IF s.exists THEN "punch" ELSE "put"]
Put ==
 /\ s.pc="put"
 /\ s'=[s EXCEPT !.pc="punch", !.nr[1]=1, !.op="update", !.writes=1]
Punch ==
 /\ s.pc="punch"
 /\ s'=[s EXCEPT !.pc="pack", !.writes=@+1,
         !.op=IF s.writes=0 THEN "dkey" ELSE @]
ExternalWrite ==
 /\ s.turn=1 /\ s.pc \in {"put","punch","pack","commit"} /\ ~s.exists
 /\ s'=[s EXCEPT !.exists=TRUE, !.external=TRUE]
Pack ==
 /\ s.pc="pack"
 /\ s'=[s EXCEPT !.pc="commit", !.sent=s.nr[1]]
End ==
 /\ s.pc="commit"
 /\ s'=[s EXCEPT !.pc=IF s.external /\ s.turn=1 THEN "restart" ELSE "done"]
Clean ==
 /\ s.pc="restart"
 /\ s'=[s EXCEPT !.turn=2, !.writes=0, !.op="-", !.pc="lookup",
         !.nr=IF Policy="reset" THEN <<0,0>> ELSE @]
Next == Lookup \/ Put \/ Punch \/ ExternalWrite \/ Pack \/ End \/ Clean
Wire == s.pc="commit" => s.sent = (IF s.op="dkey" THEN 0 ELSE 1)
NoSecond == ~(s.pc="done" /\ s.turn=2 /\ s.op="dkey" /\ s.sent=0)
=============================================================================

----------------------------- MODULE Owner ---------------------------------
EXTENDS Naturals
CONSTANT Bug
VARIABLE o
\* One old handle, one forwarding ULT and one replacement in the same slot.
Init == o = [pc |-> "io", slot |-> "old", tls |-> TRUE, leader |-> FALSE,
             child |-> TRUE, freed |-> FALSE, lost |-> FALSE, second |-> FALSE]
YieldIO ==
  /\ o.pc = "io"
  /\ o' = [o EXCEPT !.pc = "wait", !.tls = (Bug = "tls")]
ForwardExit ==
  /\ o.child /\ o' = [o EXCEPT !.child = FALSE]
Promote ==
  /\ o.pc = "wait" /\ ~o.leader
  /\ o' = [o EXCEPT !.leader = TRUE]
Cleanup ==
  /\ o.pc = "wait" /\ o.slot = "old" /\ (~o.leader \/ Bug = "cleanupLeader")
  /\ o' = [o EXCEPT !.slot = "absent", !.lost = o.leader]
Replace ==
  /\ o.slot = "absent" /\ o.pc = "wait"
  /\ o' = [o EXCEPT !.slot = "new"]
PeerCommit ==
  /\ o.slot = "old" /\ o.pc = "wait"
  /\ o' = [o EXCEPT !.slot = "committed"]
Resume ==
  /\ o.pc = "wait"
  /\ o' = [o EXCEPT !.pc = "return",
            !.lost = @ \/ (o.slot = "new" /\ Bug = "wrongSlot"),
            !.second = (o.slot = "committed" /\ Bug = "again")]
Release ==
  /\ o.pc = "return" /\ (~o.child \/ Bug = "freeChild")
  /\ o' = [o EXCEPT !.freed = TRUE, !.pc = "end"]
Next == YieldIO \/ ForwardExit \/ Promote \/ Cleanup \/ Replace \/ PeerCommit \/ Resume \/ Release
NoTLS == o.pc # "io" => ~o.tls
OwnEntry == ~o.lost
NoRepeat == ~o.second
HandleLive == o.child => ~o.freed
=============================================================================

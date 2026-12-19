------------------------------ MODULE Recovery ------------------------------
EXTENDS Cluster
VARIABLE cut
av == <<s,cut>>
Begin == Init /\ cut = "open"
\* Keep every reachable prefix. After the cut allow only reliable drain steps.
Choose ==
  /\ cut = "open" /\ UNCHANGED s
  /\ ( (s.ack /\ Enough /\ s.st[L] # "GC" /\ cut' = "commit")
       \/ (s.rs = "abort" /\ cut' = "abort") )
Finish == Drain \/ ResyncAbort \/ ResyncLocal \/ FinishAbort(2) \/ FinishAbort(3)
Step == (cut = "open" /\ Next /\ UNCHANGED cut) \/ Choose
        \/ (cut # "open" /\ Finish /\ UNCHANGED cut)
Fair(a) == WF_av(cut # "open" /\ a /\ UNCHANGED cut)
Stable == Begin /\ [][Step]_av /\ Fair(PreparedReply(3)) /\ Fair(Success) /\ Fair(RefreshMbs)
          /\ Fair(RecoverOOM) /\ Fair(Scan) /\ Fair(Ack)
          /\ Fair(Start) /\ Fair(Check) /\ Fair(Recheck) /\ Fair(LocalCommit)
          /\ Fair(Commit(2)) /\ Fair(Commit(3)) /\ Fair(Ask) /\ Fair(Reply)
          /\ Fair(Apply) /\ Fair(ResyncAbort) /\ Fair(ResyncLocal)
          /\ Fair(FinishAbort(2)) /\ Fair(FinishAbort(3))
RecoveryDone == (cut = "commit") ~> Settled
AbortDone == (cut = "abort") ~> (\A t \in Live : s.st[t] \in {"A","N"})
=============================================================================

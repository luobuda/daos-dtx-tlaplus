--------------------------- MODULE ClusterRead ---------------------------
EXTENDS Cluster, ILogTable
CONSTANT Version
\* Stage 1 punches an existing key; Stage 2 puts bar. A later client probes
\* update eligibility for the same key after refresh, resync or normal commit.
Lookup(parent,p,u) ==
 (IF Version = "master" THEN Master ELSE Patched)[1 + 16*parent + 4*p + u] = 1
Eligible(kind) ==
 IF kind = "akey" THEN Lookup(0,1,2)
 ELSE Lookup(0,1,2) /\ Lookup(1,0,2)
ReadAt(t,ep) ==
 CASE ep = 1 -> "foo"
   [] Has(t) -> "bar"
   [] t = 3 /\ s.orphan -> "uncertain"
   [] s.st[t] = "P" -> IF Bug = "earlyP" THEN "bar"
                         ELSE IF Bug = "oldP" THEN "foo" ELSE "retry"
   [] s.st[t] \in {"W","B","X"} -> "retry"
   [] OTHER -> "foo"
NoLeak == \A t \in Live : ReadAt(t,2) = "bar" => Proof
NoOld == s.ack => \A t \in Live : ReadAt(t,2) # "foo"
ReadAgreement == \A t \in Live : \A k \in {"akey","dkey"} :
  Has(t) /\ ReadAt(t,2) = "bar" => Eligible(k)
AfterRecovery == (L = 2 /\ s.st[2] = "C" /\ s.st[3] = "C") => ReadAgreement
\* Focused schedule: ACK, exclusion, recovery. Disable direct remote
\* commit, so target 3 must learn the decision through a new refresh.
RecoveryPath ==
  \/ (L = 1 /\ ((\E t \in Live : Stage(t) \/ PreparedReply(t)) \/ Success \/ Ack \/ (s.ack /\ Crash)))
  \/ (L = 2 /\ (Start \/ Check \/ Recheck \/ Ask \/ Reply \/ Apply \/ LocalCommit))
NoRefreshCommit == ~(L = 2 /\ s.ack /\ s.st[2] = "C" /\ s.st[3] = "C")
=============================================================================

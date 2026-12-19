------------------------------ MODULE Failover ------------------------------
EXTENDS Cluster
VARIABLE restart
\* Target 3 restarts after DTX_CHECK. Volatile fence/refresh are lost.
\* The durable entry version (updated) and old messages survive.
Reboot ==
  /\ restart = "up" /\ s.down = {1} /\ 3 \in s.fence /\ s.st[3] = "P"
  /\ restart' = "boot"
  /\ s' = [s EXCEPT !.fence = @ \ {3}, !.ref = "idle"]
MapReady ==
  /\ restart = "boot" /\ UNCHANGED s
  /\ restart' \in (CASE Bug = "staleMap" -> {"v1"}
                     [] Bug = "readmit" -> {"v3"}
                     [] OTHER -> {"v2"})
\* Map v1 still sees A healthy. v2 excludes A, v3 readmits A.
\* Before restart, permit RPCs racing CHECK under the older map.
Deny(t) == t = 3 /\ restart = "v2" /\ Bug # "pre19828"
Receive(t) ==
  /\ t \in s.old /\ UNCHANGED restart
  /\ s' = [s EXCEPT !.old = @ \ {t},
           !.st[t] = IF t \in Live /\ ~Deny(t) /\ Abortable(t,1) THEN "B" ELSE @]
Normal == Extra \/ RefreshMbs \/ Again \/ Resend \/ Success \/ FailCPD \/ LocalAbort \/ Crash \/ LoseGroup
       \/ Start \/ Check \/ CheckTimeout \/ Recheck \/ ResyncAbort \/ ResyncLocal
       \/ Partial \/ LocalCommit \/ Ask \/ Reply \/ Apply \/ Aggregate
       \/ \E t \in T : Stage(t) \/ PreparedReply(t) \/ TimeoutRPC(t) \/ FinishAbort(t)
                        \/ Commit(t) \/ Observe(t)
Begin == Init /\ restart = "up"
Step == Reboot \/ MapReady
        \/ (restart # "boot" /\ ( (Normal /\ UNCHANGED restart) \/ (\E t \in T : Receive(t))))
=============================================================================

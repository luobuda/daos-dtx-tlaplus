------------------------------- MODULE Local -------------------------------
EXTENDS Naturals
CONSTANTS Bug, Profile
VARIABLE x
\* One XID, two epoch attempts. "h" is the ULT that may still return from IO.
\* b is the suspended abort ULT, or a delayed abort on preparing.
Init == x = [e |-> 1, h |-> 1, phase |-> "active", b |-> "none",
             ops |-> {}, done |-> {}, ack |-> FALSE, visible |-> {},
             reboot |-> FALSE, indexed |-> TRUE, validate |-> FALSE,
             badEpoch |-> FALSE, pending |-> {}, failed |-> FALSE]
Protected == {"M","committing","C","partial"}
Write(i) ==
  /\ x.phase = "active" /\ x.h = x.e /\ i \notin x.ops
  /\ x' = [x EXCEPT !.ops = @ \cup {i},
            !.visible = IF Bug = "earlyVisible" THEN {i} ELSE @]
Prepare ==
  /\ x.phase = "active" /\ x.ops = {1,2}
  /\ x' = [x EXCEPT !.phase = "preparing"]
 \* WAL success is durable even when the sponsor has not resumed.
WalDurable ==
  /\ x.phase = "preparing"
  /\ x' = [x EXCEPT !.phase = "wal"]
WalRollback ==
  /\ x.phase = "preparing" /\ (x.b = "none" \/ Profile # "pre19696")
  /\ x' = [x EXCEPT !.phase = "A", !.ops = {}, !.b = "none", !.validate = TRUE]
FinishPrepare ==
  /\ x.phase = "wal"
  /\ x' = [x EXCEPT !.phase = IF x.b = "deferred" /\ Profile = "pre19696"
                                THEN "diskOnly" ELSE "P",
            !.b = IF @ = "deferred" THEN "forced" ELSE @]
\* Delayed first-epoch ABORT, current cleanup and duplicate requests.
QueueAbort ==
  /\ x.e = 1 /\ x.phase \in {"active","preparing","wal","P"}
  /\ x' = [x EXCEPT !.pending = {1}]
Abort(e) ==
  /\ e = x.e \/ e \in x.pending
  /\ x.indexed /\ x.b = "none"
  /\ x.phase \in {"active","preparing","wal","P"} \/ (Bug = "abortReady" /\ x.phase \in Protected)
  /\ e = x.e \/ Bug = "noEpoch"
  /\ x' = [x EXCEPT !.b = CASE x.phase \in {"preparing","wal"} -> "deferred"
                                 [] x.phase = "active" -> "none"
                                 [] OTHER -> "pin",
           !.phase = IF @ = "active" THEN "A" ELSE @,
           !.done = IF x.phase = "active" THEN @ \cup {x.e} ELSE @,
           !.ops = IF x.phase = "active" THEN {} ELSE @,
           !.validate = TRUE, !.pending = @ \ {e},
           !.badEpoch = (e # x.e)]
AbortEnd ==
  /\ x.b \in {"pin","forced"}
  /\ x' = [x EXCEPT !.phase = "A", !.done = @ \cup {x.e}, !.b = "none", !.ops = {}]
AbortPinError ==
  /\ x.b = "pin" /\ ~x.failed
  /\ x' = [x EXCEPT !.b = "none", !.failed = TRUE]
\* Concurrent COMMIT/REFRESH is delivered independently of the local owner.
\* Remote decision provenance is checked separately in Cluster.
CommitRPC ==
  /\ x.indexed /\ x.phase = "P"
  /\ x.b = "none" \/ Bug = "commitDuringAbort"
  /\ x' = [x EXCEPT !.phase = "committing", !.validate = TRUE]
LeaderEnd ==
  /\ x.h > 0 /\ x.phase \in {"P","A"} /\ x.indexed
  \* Only in the conditional probe, allow a successful leader while a
  \* non-owner abort of its PREPARED entry is suspended in pin.
  /\ LET pinRace == Profile = "pinRace" /\ x.b = "pin" /\ x.validate
         ok == x.h = x.e /\ x.phase = "P" /\ (x.b = "none" \/ pinRace)
         publish == ok \/ (Bug = "noValidation" /\ x.validate)
     IN x' = [x EXCEPT !.h = 0, !.phase = IF publish THEN "M" ELSE @,
              !.ack = @ \/ publish, !.validate = FALSE,
              !.badEpoch = publish /\ x.h # x.e]
Partial ==
  /\ x.phase = "M" /\ x' = [x EXCEPT !.phase = "partial"]
Persist ==
  /\ x.phase \in {"M","partial","committing"}
  /\ x' = [x EXCEPT !.phase = "C", !.visible = x.ops]
\* New epoch only after old entry was removed. Old ULT may still hold the handle.
Restart ==
  /\ x.phase = "A" /\ x.e = 1 /\ x.indexed
  /\ x' = [x EXCEPT !.phase = "active", !.e = 2,
            !.h = IF @ = 0 THEN 2 ELSE @, !.validate = x.h # 0]
ReleaseOld ==
  /\ x.e = 2 /\ x.h = 1
  /\ x' = [x EXCEPT !.h = 2, !.validate = FALSE]
\* Crash before/after atomic VOS persistence. A volatile ready bit can disappear.
Crash ==
  /\ ~x.reboot
  /\ LET unprepared == x.phase \in {"active","preparing"}
     IN x' = [x EXCEPT !.reboot = TRUE, !.indexed = FALSE, !.h = 0,
              !.b = "none", !.validate = FALSE,
              !.ops = IF unprepared THEN {} ELSE @,
              !.phase = CASE unprepared -> "A"
                         [] @ \in {"M","committing","wal","diskOnly"} -> "P"
                         [] OTHER -> @]
Reindex ==
  /\ ~x.indexed /\ x' = [x EXCEPT !.indexed = TRUE]
\* After reboot a legitimate new abort must be authorized by cluster recovery.
\* Do not inject arbitrary abort decisions into the ACKed recovery suffix.
Next == Write(1) \/ Write(2) \/ Prepare \/ WalDurable \/ WalRollback \/ FinishPrepare \/ QueueAbort
        \/ ((~x.reboot \/ ~x.ack) /\ (Abort(1) \/ Abort(2)))
        \/ AbortEnd \/ AbortPinError \/ CommitRPC \/ LeaderEnd \/ Partial
        \/ Persist \/ Restart \/ ReleaseOld \/ Crash \/ Reindex
Exclusive == ~(x.phase \in Protected /\ x.b # "none")
NoResurrection == x.phase \in Protected => x.e \notin x.done
EpochGuard == ~x.badEpoch
AtomicCPD == x.visible = {} \/ (x.visible = {1,2} /\ x.phase = "C")
AckValid == x.ack => (x.ops = {1,2} /\ x.phase \in Protected \cup {"P"} /\ x.b = "none")
 \* dtx_rec_release requires dae_preparing || dae_prepared if need_release.
ReleasePrepared == x.b = "forced" => x.phase = "P"
NoDurableWindow == ~(x.phase = "wal" /\ x.b = "deferred")
NoDeferred == x.b # "forced"
NoPinRetry == ~(x.failed /\ x.b = "pin")
NoReusedEntry == ~(x.h = 1 /\ x.e = 2 /\ 1 \in x.pending)
NoReindex == ~(x.reboot /\ x.indexed /\ x.ack /\ x.phase = "P")
=============================================================================

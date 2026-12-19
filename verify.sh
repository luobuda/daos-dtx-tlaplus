#!/bin/bash
set -eu
cd "$(dirname "$0")"
out=$(mktemp -d)
echo "TLC logs and generated configs: $out"
for m in Cluster Local Recovery; do
  ./test.sh "$m" >"$out/$m.log" 2>&1 || { tail -50 "$out/$m.log"; exit 1; }
  grep -q 'Model checking completed. No error' "$out/$m.log"
  echo "$m PASS"
  grep -E '^[0-9]+ states generated|depth of the complete' "$out/$m.log"
done
expect_trace() {
  m=$1; key=$2; re=$3; log="$out/$key.log"; cfg="$out/$key.cfg"
  if [[ "$key" == pre19696 || "$key" == pinRace ]]; then
    sed "s/\"guarded\"/\"$key\"/" "$m.cfg" >"$cfg"
  elif [[ "$key" == No* ]]; then
    sed "s/^INVARIANT .*/INVARIANT $key/" "$m.cfg" >"$cfg"
  else
    sed "s/\"none\"/\"$key\"/" "$m.cfg" >"$cfg"
  fi
  rc=0
  ./test.sh -config "$cfg" "$m" >"$log" 2>&1 || rc=$?
  if [[ $rc != 12 ]] || ! grep -Eq "^Error: Invariant ($re) is violated" "$log"; then
    tail -25 "$log"; exit 1
  fi
  echo "$key expected trace ($(grep -c '^State ' "$log") states)"
}
for k in earlyAck noFence skipRecheck blindRefresh noUncertain unchangedMbs; do
  expect_trace Cluster "$k" 'Agreement|Monotone|AckStable'
done
for k in noEpoch abortReady noValidation commitDuringAbort earlyVisible; do
  expect_trace Local "$k" 'Exclusive|EpochGuard|AtomicCPD|AckValid|NoResurrection'
done
for k in NoOOM NoOldRefresh NoLostReply NoOrphan NoLatePrepare NoLateRPC NoCorrupt NoPartialRefresh NoStaleAbort NoLateResend NoLostAckLeader NoRefreshAbort; do
  expect_trace Cluster "$k" "$k"
done
expect_trace Local pre19696 ReleasePrepared
expect_trace Local pinRace Exclusive
for k in NoDurableWindow NoDeferred NoPinRetry NoReusedEntry NoReindex; do
  expect_trace Local "$k" "$k"
done

sed 's/"none"/"noRescan"/' Recovery.cfg >"$out/noRescan.cfg"
rc=0
./test.sh -config "$out/noRescan.cfg" Recovery >"$out/noRescan.log" 2>&1 || rc=$?
if [[ "$rc" != 13 ]] || ! grep -q 'Temporal property RecoveryDone was violated' "$out/noRescan.log"; then
  tail -30 "$out/noRescan.log"; exit 1
fi
echo "noRescan expected temporal counterexample"

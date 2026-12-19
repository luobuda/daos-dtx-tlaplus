#!/usr/bin/env python3
"""Run from any directory. Write TLC logs, configurations and report in a fresh temp directory."""
import pathlib,subprocess,tempfile,re,sys
root=pathlib.Path(__file__).resolve().parent.parent
out=pathlib.Path(tempfile.mkdtemp(prefix='daos-fan-'))
print(out,flush=True)
cases={'Failover':'pre19828 staleMap readmit','Wal':'lostPrepared doubleUndo rollbackCos dangling',
'Collective':'spin foreign lostBusy oldAsMissing','Maintenance':'underflow yieldCount requeue duplicate noRef flushStop',
'Boot':'skipScan noGate splitElection skipDrain skipNet skipOrphan earlyRebuild noWait',
'Cpd':'sameEpoch readOnly reuse sameMap noOp'}
expected=dict(zip('pre19828 staleMap readmit lostPrepared doubleUndo rollbackCos dangling spin foreign lostBusy oldAsMissing underflow yieldCount requeue duplicate noRef flushStop skipScan noGate splitElection skipDrain skipNet skipOrphan earlyRebuild noWait sameEpoch readOnly reuse sameMap noOp'.split(),
'Agreement Agreement Agreement PreparedBeforeRelease NoDoubleUndo CosAgrees Detached Ends Correct Correct Correct CountMatches CountMatches QueueSafe QueueSafe Lifetime QueueSafe Resolved NoStale SameLeader SameLeader Resolved Resolved Barrier NoLiveFree SingleSponsor Modified Valid Valid Evidence'.split()))
cases["Partial"]="dropHeader undoPartial staleNegative"
expected.update(dropHeader="KeepEvidence",undoPartial="NoUndo",staleNegative="NoUndo")
cases.update(Replay="noIndex earlyMissing resurrect trustOld retainRecords notPrepared clearEarly",Dispatch="doubleSignal secondOwner duplicateId invalidTx")
expected.update(noIndex="Progress",earlyMissing="NoMissing",resurrect="IndexSafe",trustOld="HeaderOnly",retainRecords="HeaderOnly",notPrepared="Recovered",clearEarly="ExactlyOnce",doubleSignal="SingleSignal",secondOwner="SingleOwner",duplicateId="SingleCopy",invalidTx="ValidTx")
cases["Owner"]="tls cleanupLeader wrongSlot again freeChild"
expected.update(tls="NoTLS",cleanupLeader="OwnEntry",wrongSlot="OwnEntry",again="NoRepeat",freeChild="HandleLive")
def execute(m,b):
 name=m+'-'+b
 cfg=out/(name+'.cfg')
 cfg.write_text((root/'nasf'/(m+'.cfg')).read_text().replace('"none"','"'+b+'"'))
 r=subprocess.run(['./test.sh','-config',str(cfg),'nasf/'+m],cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
 s=r.stdout
 (out/(name+'.log')).write_text(s)
 ok=(r.returncode==0 and 'Model checking completed. No error' in s) if b=='none' else (r.returncode==(13 if b in ("spin","noIndex") else 12) and re.search(r'Error: (Invariant|Temporal property) '+expected[b]+r' (is|was) violated',s))
 line=next((l for l in s.splitlines() if l.startswith('Error:') or 'distinct states found' in l and 'Progress' not in l),'?')
 print(name,'OK' if ok else 'FAIL',r.returncode,line,flush=True)
 return bool(ok)
results=[execute(m,b) for m,bs in cases.items() for b in ['none']+bs.split()]
if not all(results):sys.exit(1)

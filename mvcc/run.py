from pathlib import Path
import subprocess,sys,re
here=Path(__file__).resolve().parent
root=here.parent
out=here/'logs'
out.mkdir(exist_ok=True)
subprocess.run([sys.executable,str(here/'oracle.py')],check=True)
def run(name,version,focus,inv,fail=None,fault=None):
    m='Snapshot' if fault else 'MVCC'
    cfg=(root/'MVCC.cfg').read_text().replace('"patched"',f'"{version}"').replace('"all"',f'"{focus}"')
    if fault:
        cfg=f'CONSTANT Fault = "{fault}"\n'+cfg.replace('INIT Init','INIT Begin').replace('NEXT Next','NEXT Step')
    cfg=re.sub('INVARIANT .*','INVARIANT '+inv,cfg)
    path=out/(name+'.cfg')
    path.write_text(cfg)
    proc=subprocess.run(['./test.sh','-config',str(path),m],cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
    s=proc.stdout
    (out/(name+'.log')).write_text(s)
    ok=(proc.returncode==12 and f'Invariant {fail} is violated' in s) if fail else (proc.returncode==0 and 'Model checking completed. No error' in s)
    if not ok: sys.exit(name+' unexpected result\n'+s[-1100:])
    count=re.search(r'(\d+) distinct states found',s)[1]
    hist=re.findall(r'hist \|-> ([^\n]+)',s)
    print(name, count, 'PASS' if not fail else fail+' trace '+str(hist[-1:]),flush=True)
for f in ['all','punchA','punchD']:
    run('master-'+f,'master',f,'Conditional','Conditional')
    run('pr-'+f,'patched',f,'Conditional OwnValue Atomic KeyState')
    if f!='all': run('witness-'+f,'patched',f,'NoBaz','NoBaz')
for op in ['insertA','insertD','condA','condD']:
    run('master-'+op,'master','all','Check'+op,'Check'+op)
run('master-post','master','all','KeyState','KeyState')
for fault,fail in [('none',None),('dirty','SnapshotOK'),('noReadTS','SnapshotOK'),('noBound','BoundOK')]:
    run('snapshot-'+fault,'patched','all','SnapshotOK BoundOK Conditional Atomic KeyState',fail,fault)
for name,version,bug,prop,fail in [
    ('cluster-pr','patched','none','Agreement AckStable NoLeak NoOld ReadAgreement',None),
    ('cluster-master','master','none','ReadAgreement','ReadAgreement'),
    ('cluster-failover','master','none','AfterRecovery','AfterRecovery'),
    ('refresh-master','master','none','AfterRecovery','AfterRecovery'),
    ('refresh-pr','patched','none','AfterRecovery NoLeak NoOld',None),
    ('refresh-witness','patched','none','NoRefreshCommit','NoRefreshCommit'),
    ('cluster-dirty','patched','earlyP','NoLeak','NoLeak'),
    ('cluster-stale','patched','oldP','NoOld','NoOld')]:
    cfg=out/(name+'.cfg')
    step='RecoveryPath' if name.startswith('refresh-') else 'Next'
    cfg.write_text(f'CONSTANT Version = "{version}"\nCONSTANT Bug = "{bug}"\nINIT Init\nNEXT {step}\nINVARIANT {prop}\nCHECK_DEADLOCK FALSE\n')
    proc=subprocess.run(['./test.sh','-config',str(cfg),'ClusterRead'],cwd=root,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
    s=proc.stdout
    (out/(name+'.log')).write_text(s)
    ok=(proc.returncode==12 and f'Invariant {fail} is violated' in s) if fail else (proc.returncode==0 and 'Model checking completed. No error' in s)
    if not ok: sys.exit(name+' unexpected result\n'+s[-1100:])
    print(name,re.search(r'(\d+) distinct states found',s)[1],fail or 'PASS',flush=True)

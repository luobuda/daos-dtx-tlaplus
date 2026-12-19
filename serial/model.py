from pathlib import Path
import re,subprocess
here=Path(__file__).resolve().parent
out=here/'logs'
out.mkdir(exist_ok=True)
def run(name,n,w,c,b,pattern='any',bug='none',expected=None):
    inv=expected or 'Serializable EpochOrder ReadFence'
    cfg=out/(name+'.cfg')
    cfg.write_text(f'''CONSTANTS N = {n} Width = {w} Capacity = {c} Buckets = {b} Pattern = "{pattern}" Fault = "{bug}"
INIT Init
NEXT Next
INVARIANT {inv}
CHECK_DEADLOCK FALSE
''')
    r=subprocess.run(['./test.sh','-config',str(cfg),'Multi'],cwd=here.parent,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
    s=r.stdout
    (out/(name+'.log')).write_text(s)
    ok=(r.returncode==12 and f'Invariant {inv} is violated' in s) if expected else (r.returncode==0 and 'Model checking completed. No error' in s)
    if not ok: raise RuntimeError(name+s[-900:])
    print(name, re.search(r'(\d+) distinct states found',s)[1],expected or 'PASS',flush=True)
for b in ['drop','skipTS','skipWait']:
    run(b,2,2,1,2,bug=b,expected='Serializable')
run('overlap',6,6,2,6,'ring',expected='NoOverlap')
run('commits',4,4,2,4,'ring',expected='NoFullCommit')
run('default',3,2,1,2)
run('collision',3,2,1,1)
run('ring',6,6,2,6,'ring')
run('four',4,2,1,2)
for mode in ['master','resident','multi']:
    path=out/(mode+'.cfg')
    path.write_text(f'CONSTANT Mode = "{mode}"\nINIT Init\nNEXT Next\nINVARIANT SerializableIfCommitted\nCHECK_DEADLOCK FALSE\n')
    r=subprocess.run(['./test.sh','-config',str(path),'EqualEpoch'],cwd=here.parent,text=True,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
    (out/(mode+'.log')).write_text(r.stdout)
    ok=(r.returncode==12 and 'Invariant SerializableIfCommitted is violated' in r.stdout) if mode=='master' else (r.returncode==0 and 'Model checking completed. No error' in r.stdout)
    if not ok: raise RuntimeError(r.stdout[-900:])
    print(mode,re.search(r'(\d+) distinct states found',r.stdout)[1], 'expected counterexample' if mode=='master' else 'PASS',flush=True)

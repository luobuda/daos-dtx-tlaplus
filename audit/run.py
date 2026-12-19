"""Check both reducer implementations and protocol regressions against local patches."""
import subprocess as sp, tempfile, shutil, re
from pathlib import Path
import os
repo = Path(__file__).resolve().parents[1]
daos = Path(os.environ.get("DAOS_ROOT", repo.parent / "daos")).expanduser().resolve()
jar = Path(os.environ.get("TLA2TOOLS_JAR", daos / "tla2tools.jar")).expanduser().resolve()
here=Path(__file__).resolve().parent
root=here.parent
out=here/'logs'
out.mkdir(exist_ok=True)
def match(file,pat):
    return re.search(pat,file.read_text(),re.M|re.S)[0]
def run(name,module,policy,inv,fail=False):
    cfg=out/(name+'.cfg')
    cfg.write_text(f'CONSTANT Policy = "{policy}"\nINIT Init\nNEXT Next\nINVARIANT {inv}\nCHECK_DEADLOCK FALSE\n')
    r=sp.run(['./test.sh','-config',str(cfg),'audit/'+module],cwd=root,text=True,stdout=sp.PIPE,stderr=sp.STDOUT)
    s=r.stdout
    (out/(name+'.log')).write_text(s)
    ok=(r.returncode==12 and 'Invariant '+inv+' is violated' in s) if fail else (r.returncode==0 and 'Model checking completed. No error' in s)
    if not ok: raise RuntimeError(s[-1000:])
    print(name,'trace '+inv if fail else 'PASS',re.search(r'(\d+) distinct states found',s)[1],flush=True)
with tempfile.TemporaryDirectory() as d:
    p=Path(d)
    files=['src/dtx/dtx_common.c','src/object/obj_tx.c']
    for f in files:
        (p/f).parent.mkdir(parents=True,exist_ok=True)
        shutil.copy(daos/f,p/f)
    shutil.copy(root/'CheckRules.tla',p)
    enum=match(daos/'src/include/daos/dtx.h',r'^enum dtx_status \{.*?^\};')
    # Reconstruct the older input in the temporary copy when the patch has landed.
    for n in [19779,19832]:
        patch = str(here / f'{n}.diff')
        if sp.run(['git','apply','--reverse','--check',patch],cwd=p,stderr=sp.DEVNULL).returncode == 0:
            sp.run(['git','apply','--reverse',patch],cwd=p,check=True)
    for mode in ['ReduceCheck','Upstream']:
        if mode=='Upstream':
            for n in [19779,19832]:
                sp.run(['git','apply',str(here/f'{n}.diff')],cwd=p,check=True)
        fn=match(p/files[0],r'^dtx_merge_check_result\(.*?^\}')
        c='#include <stdio.h>\nenum { DER_EXCLUDED=1, DER_NONEXIST=2, DER_IO=3, DER_INPROGRESS=4, DER_TIMEDOUT=5, DER_EP_OLD=6 };\n'+enum+'\nvoid\n'+fn+r'''
int main(void){
 for(int a=-6;a<=8;a++)for(int b=-6;b<=8;b++){
  int r=a; dtx_merge_check_result(&r,b);
  printf("<<%d,%d,%d>>\n",a,b,r);
 }
}'''
        (p/'probe.c').write_text(c)
        sp.run(['cc','-std=c11','-Wall','-Werror','probe.c','-o','probe'],cwd=p,check=True)
        rows=sp.check_output(['./probe'],cwd=p,text=True).splitlines()
        assert len(rows)==225
        (p/'Oracle.tla').write_text('---- MODULE Oracle ----\nEXTENDS CheckRules\nVARIABLE v\nInit == v \\in {'+',\n'.join(rows)+'}\nNext == UNCHANGED v\nExact == '+mode+'(v[1],v[2]) = v[3]\n====\n')
        (p/'Oracle.cfg').write_text('INIT Init\nNEXT Next\nINVARIANT Exact\n')
        with (out/(mode+'.log')).open('w') as log:
            sp.run(['java','-XX:+UseParallelGC','-cp',str(jar),'tlc2.TLC','-workers','1','Oracle'],cwd=p,stdout=log,stderr=sp.STDOUT,check=True)
        print(mode,'225 C comparisons PASS',flush=True)
run('slot-local','RestartPacking','local','Wire',True)
run('slot-19832','RestartPacking','reset','Wire')
run('slot-witness','RestartPacking','reset','NoSecond',True)
run('rank-local','CollectiveCheck','local','Foreign',True)
run('rank-19779','CollectiveCheck','oid','Correct FailClosed')
run('old-bio','BioReuse','pre19822','AckDurable',True)
run('wait-error','BioReuse','skipPoll','AckDurable',True)
run('bio-19822','BioReuse','wait','SafeReuse AckDurable')
run('bio-witness','BioReuse','wait','NoRetry',True)

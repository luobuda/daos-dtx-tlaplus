"""Compile DAOS's pure result reducer in isolation, feed outcomes to TLC."""
from pathlib import Path
import os
repo = Path(__file__).resolve().parent
daos = Path(os.environ.get("DAOS_ROOT", repo.parent / "daos")).expanduser().resolve()
jar = Path(os.environ.get("TLA2TOOLS_JAR", daos / "tla2tools.jar")).expanduser().resolve()
import re, shutil, subprocess, tempfile
here = Path(__file__).resolve().parent
src = daos/'src'
def extract(file,pattern):
    return re.search(pattern,(src/file).read_text(),re.S|re.M)[0]
enum = extract('include/daos/dtx.h',r'^enum dtx_status \{.*?^\};')
fn = extract('dtx/dtx_common.c',r'^dtx_merge_check_result\(.*?^\}')
c = '''#include <stdio.h>
enum { DER_EXCLUDED=1, DER_NONEXIST=2, DER_IO=3, DER_INPROGRESS=4, DER_TIMEDOUT=5, DER_EP_OLD=6 };
''' + enum + '\nvoid\n' + fn + '''
int main(void) {
  for(int a=-6;a<=8;a++) for(int b=-6;b<=8;b++){
    int r=a;
    dtx_merge_check_result(&r,b);
    printf("%d %d %d\\n",a,b,r);
  }
}
'''
with tempfile.TemporaryDirectory() as d:
    p=Path(d)
    (p/'check.c').write_text(c)
    subprocess.run(['cc','-std=c11','-Wall','-Werror','check.c','-o','check'],cwd=p,check=True)
    data=subprocess.check_output(['./check'],cwd=p,text=True).splitlines()
    if len(data)!=225: raise RuntimeError('incomplete C oracle')
    rows=',\n'.join('<<'+','.join(line.split())+'>>' for line in data)
    shutil.copy(here/'CheckRules.tla',p)
    spec = (r'''---------------- MODULE Oracle ----------------
EXTENDS CheckRules
VARIABLE v
Init == v \in {''' + rows + r'''}
Next == UNCHANGED v
Exact == ReduceCheck(v[1],v[2]) = v[3]
\* Three responses, any order, including duplicates and errors.
Priority == \A k \in (-5)..8 :
  LET replies == {v[1],v[2],k}
      result == ReduceCheck(ReduceCheck(ReduceCheck(0,v[1]),v[2]),k)
      d == Decision(result,FALSE)
  IN /\ (replies \cap Evidence # {} => d = "yes")
     /\ (replies \cap Evidence = {} /\ Missing \in replies => d = "no")
     /\ (d = "corrupt" => Prepared \in replies)
=================================================
''')
    if 'DER_EP_OLD' in fn:
        spec = spec.replace('ReduceCheck(', 'Upstream(').replace('(-5)', '(-6)')
        spec = spec.replace(r'Prepared \in replies', r'(Prepared \in replies \/ Excluded \in replies)')
        spec = spec.replace(r'Missing \in replies =>', r'Busy \notin replies /\ OldEpoch \notin replies /\ Missing \in replies =>')
    (p/'Oracle.tla').write_text(spec)
    (p/'Oracle.cfg').write_text('INIT Init\nNEXT Next\nINVARIANT Exact Priority\n')
    subprocess.run(['java','-XX:+UseParallelGC','-cp',str(jar),
                    'tlc2.TLC','-workers','1','Oracle'],cwd=p,check=True)

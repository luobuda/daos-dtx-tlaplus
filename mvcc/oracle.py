"""Compile isolated ilog functions from the checkout and a temporary PR copy."""
from pathlib import Path
import os
repo = Path(__file__).resolve().parents[1]
daos = Path(os.environ.get("DAOS_ROOT", repo.parent / "daos")).expanduser().resolve()
import re, shutil, subprocess, tempfile
here=Path(__file__).resolve().parent
root= daos
def extract(text,name):
    return re.search(r'^'+name+r'\(.*?^\}',text,re.M|re.S)[0]
def compile_case(base):
    vos=base/'src/vos'
    ilog=(vos/'vos_ilog.c').read_text()
    header=(root/'src/vos/ilog.h').read_text()
    internal=(root/'src/vos/vos_internal.h').read_text()
    code=(here/'shim.h').read_text()
    for source,name in [(header,'ilog_has_punch'),(header,'ilog_is_punch'),
                        (internal,'vos_epc_punched'),(ilog,'vos_ilog_punched'),
                        (ilog,'vos_ilog_punch_covered'),(ilog,'vos_parse_ilog'),
                        (ilog,'vos_ilog_update_check')]:
        code+='\n'+('int ' if name in ('vos_parse_ilog','vos_ilog_update_check') else 'bool ')+extract(source,name)+'\n'
    (base/'case.c').write_text(code+(here/'driver.c').read_text())
    subprocess.run(['cc','-std=c11','-Wall','-Werror','case.c','-o','case'],cwd=base,check=True)
    vals=subprocess.check_output(['./case'],cwd=base,text=True).split()
    later=subprocess.check_output(['./case','after'],cwd=base,text=True).split()
    if later!=vals: raise RuntimeError('later epoch needs a separate table')
    assert len(vals)==64 and set(vals)=={'0','1'}
    return vals
with tempfile.TemporaryDirectory() as d:
    base=Path(d)
    for f in ['vos_ilog.c','vos_ilog.h','tests/vts_pm.c']:
        rel=Path('src/vos')/f
        (base/rel).parent.mkdir(parents=True,exist_ok=True)
        shutil.copy(root/rel,base/rel)
    before=compile_case(base)
    subprocess.run(['git','apply',str(here/'19819.patch')],cwd=base,check=True)
    after=compile_case(base)
    (here.parent/'ILogTable.tla').write_text('---- MODULE ILogTable ----\n'+
        'Master == <<'+','.join(before)+'>>\nPatched == <<'+','.join(after)+'>>\n====\n')
    print('64 inputs per implementation (includes unreachable tuples), differing indices:',
          [i+1 for i,(a,b) in enumerate(zip(before,after)) if a!=b])

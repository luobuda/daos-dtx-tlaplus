"""Inventory tracked C sources. Lexical index, not a C parser."""
from pathlib import Path
import os
repo = Path(__file__).resolve().parent
daos = Path(os.environ.get("DAOS_ROOT", repo.parent / "daos")).expanduser().resolve()
import hashlib, re, subprocess
here = Path(__file__).resolve().parent
root = daos
def git(*args):
    return subprocess.check_output(['git', *args], cwd=root).decode().strip()
files = ['file\tlines\tsha256\tmatched_lines']
funcs = ['file\tname_line\tfunction\tDTX_or_scheduling_calls\tflag_writes']
marker = re.compile(r'dtx|(?:^|\W)(?:cpd\b|dth_|dlh_|dae_(?:prepar|abort|commit|known|need_release)|dti_hlc|dte_xid|dci_resync|dc_tx_|obj_handle_resend)', re.I)
function = re.compile(r'^(\w+)\s*\([^;{}]*?\)\s*\n\{.*?^\}', re.M|re.S)
calls = re.compile(r'\b((?:\w*(?:dtx|cpd|cos_)|dc_tx_|umem_tx_|ABT_|sched_|crt_req_|obj_handle_resend|vos_tx_)\w*)\s*\(')
flags = re.compile(r'\b((?:dae|dth|dlh|tx|spc|sc)_\w+)\s*=(?!=)')
for name in git('ls-files','--','src').splitlines():
    if not name.endswith(('.c','.h')): continue
    data = (root/name).read_bytes()
    text = data.decode(errors='replace')
    count = sum(bool(marker.search(l)) for l in text.splitlines())
    if not (count or 'dtx' in name): continue
    files.append(f'{name}\t{len(text.splitlines())}\t{hashlib.sha256(data).hexdigest()}\t{count}')
    code = re.sub(r'/\*.*?\*/|//[^\n]*',lambda m:'\n'*m[0].count('\n'),text,flags=re.S)
    for f in function.finditer(code):
        if not ('dtx' in name or marker.search(f[0])): continue
        body = f[0].split('{',1)[1]
        row = [name,str(code.count('\n',0,f.start())+1),f[1],
               ','.join(dict.fromkeys(calls.findall(body))),','.join(sorted(set(flags.findall(body))))]
        funcs.append('\t'.join(row))
for name,rows in [('sources',files),('functions',funcs)]:
    (here/(name+'.tsv')).write_text('\n'.join(rows)+'\n')
    print(name,len(rows)-1)
print(git('rev-parse','HEAD'))

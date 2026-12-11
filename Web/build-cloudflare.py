#!/usr/bin/env python3
"""Build CherryMac's configuration page and version manifest."""
import hashlib,json,os,shutil,subprocess
from pathlib import Path
from package_runtime import runtime_files
root=Path(__file__).resolve().parent
repo=root.parent
version=(repo/'VERSION').read_text().strip()
subprocess.run(['git','diff','--quiet','HEAD','--','Web','VERSION'],cwd=repo,check=True)
commit=subprocess.check_output(['git','rev-parse','HEAD'],cwd=repo,text=True).strip()
files=runtime_files(root,version)
out=root/'cloudflare-dist'
if out.exists():shutil.rmtree(out)
(out/'assets').mkdir(parents=True)
page=subprocess.check_output(['php',str(root/'index.php')],env=dict(os.environ,CHERRY_V1='1'),text=True)
if '<?php' in page or '<?=' in page:raise SystemExit('Unrendered PHP')
(out/'index.html').write_text(page)
for path in files:
 if path.parent.name=='assets':shutil.copy2(path,out/'assets'/path.name)
manifest={'format':'CherryMacOnlineRelease','version':version,'sourceCommit':commit,'features':{'keymap':True,'macros':True,'text':True,'backups':True,'recovery':True},'files':{str(p.relative_to(out)):hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(out.rglob('*')) if p.is_file()}}
(out/'release.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n')
print(f'CherryMac {version}: {out}')

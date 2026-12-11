#!/usr/bin/env python3
"""Build the same release for GitHub Pages."""
from pathlib import Path
import shutil,subprocess
root=Path(__file__).resolve().parent
subprocess.run(['python3',str(root/'build-cloudflare.py')],check=True)
out=root/'static-dist'
if out.exists():shutil.rmtree(out)
shutil.copytree(root/'cloudflare-dist',out)
(out/'.nojekyll').touch()
(out/'CNAME').write_text('cherrymac.weiaifadian.com\n')
print(out)

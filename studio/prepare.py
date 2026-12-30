"""Materialize only the production views and their audited dependencies in a clean build directory."""
from pathlib import Path
import posixpath, io, zipfile
import re
import subprocess
import sys
from fontTools import subset

base = Path(__file__).resolve().parent
target = Path(sys.argv[1]).resolve()
if not target.is_absolute() or (target.exists() and any(target.iterdir())):
    raise ValueError('Use an empty build directory')
revision = "8dc839f9d09d9e2f4c2d6b7dc13e104c162b7c82"
adapter = "features/ims/schedule/data/providers/reschedule_providers.dart"
seen = set()
source = zipfile.ZipFile(io.BytesIO(subprocess.check_output(["git","archive","--format=zip",revision,"lib"],cwd=base.parent)))
def blob(path):
    if path.startswith("lib/"): return source.read(path)
    return subprocess.check_output(["git","show",f"{revision}:{path}"],cwd=base)
def install(path, data):
    dest = target / path
    dest.parent.mkdir(parents=True,exist_ok=True)
    dest.write_bytes(data)

def visit(path):
    if path in seen:
        return
    seen.add(path)
    if path in {"main.dart","fixtures.dart",adapter}:
        src = (base / ("memory.dart" if path == adapter else path)).read_bytes()
    else:
        if ".." in path or "/data/" in path or not path.startswith(("features/","design/","domain/","core/platform/","core/errors/app_exception.dart","shared/")):
            raise ValueError(path)
        src = blob("lib/"+path)
    install("lib/"+path,src)
    for dep in re.findall(r"""(?m)^\s*(?:import|export|part)\s+['"]([^'"]+)""",src.decode()):
        if dep.startswith("package:smarter_jxufe/"):
            visit(dep.split("/",1)[1])
        elif dep.startswith(("package:flutter/","package:flutter_localizations/","package:collection/","package:uuid/","package:meta/")):
            continue
        elif dep.startswith("dart:") and dep.split(":")[1] in {"core","ui","math","collection","js_interop","async","convert","typed_data"}:
            continue
        elif ":" in dep or dep.startswith("/"):
            raise ValueError((path,dep))
        else:
            visit(posixpath.normpath(posixpath.join(posixpath.dirname(path),dep)))

visit("main.dart")
print(len(seen),"source files")
for name,dest in [('pubspec.yaml','pubspec.yaml'),('pubspec.lock','pubspec.lock'),('frame.html','web/index.html'),('bootstrap.js','web/flutter_bootstrap.js')]:
    install(dest,(base/name).read_bytes())
if not (target/'type.ttf').exists():
    install('type.ttf',blob('assets/fonts/CascadiaCode-Regular.ttf'))
    install('original.ttf',blob('assets/fonts/LXGWWenKai-Medium.ttf'))
    subset.main([str(target/'original.ttf'),'--output-file='+str(target/'body.ttf'),
        '--unicodes=U+0020-00FF,U+2000-27FF,U+3000-303F,U+FF00-FFEF,U+4E00-4EFF',
        '--text='+b''.join(bytes([a,b]) for a in range(176,248) for b in range(161,255)).decode('gb2312','ignore')+''.join((target/'lib'/x).read_text(encoding='utf-8') for x in seen),'--name-IDs=*','--name-languages=*'])

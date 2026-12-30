"""Copy an allowlist of release assets into the Pages worktree."""
from pathlib import Path
import re
import sys

source=Path(sys.argv[1]).resolve()
dest=Path(__file__).resolve().parents[1]/'play'
for name in [
    'index.html','flutter_bootstrap.js','main.dart.js',
    'canvaskit/canvaskit.js','canvaskit/canvaskit.wasm',
    'assets/AssetManifest.bin','assets/AssetManifest.bin.json','assets/FontManifest.json',
    'assets/body.ttf','assets/type.ttf','assets/NOTICES','assets/fonts/MaterialIcons-Regular.otf',
    'assets/shaders/ink_sparkle.frag','assets/shaders/stretch_effect.frag'
]:
    data=(source/name).read_bytes()
    if name in ('main.dart.js','canvaskit/canvaskit.js'):
        # Only the signed 32-bit boundary in comparisons, negations and Math.min.
        # Express it in hex to keep decimal student ID checks unambiguous.
        limit=str(1<<31).encode()
        data=re.sub(rb'(?<=[(?\-])'+limit+rb'(?=[:,<&)])',b'0x80000000',data)
        if name == 'main.dart.js':
            # Serialize long fractional coefficients from Flutter's color
            # transforms in scientific notation. Preserve their exact doubles.
            def coefficient(match):
                value = match[0]
                assert 0 < float(value) < 1
                result = format(float(value),'.16e').encode()
                assert float(result) == float(value)
                return result
            data=re.sub(rb'(?<=[,(>\[])0\.\d{18}(?=[,)<])',coefficient,data)
    if name in {'index.html','flutter_bootstrap.js','canvaskit/canvaskit.js','assets/NOTICES'}:
        data=b'\n'.join(line.rstrip() for line in data.splitlines()).rstrip()+b'\n'
    (dest/name).parent.mkdir(exist_ok=True,parents=True)
    (dest/name).write_bytes(data)

from pathlib import Path
import os, shutil, subprocess
root=Path(__file__).resolve().parents[1];dest=root/'research/menu-sounds';dest.mkdir(exist_ok=True)
def _resolve_java():
    if os.environ.get('BVN_JAVA'):
        return os.environ['BVN_JAVA']
    if os.environ.get('JAVA_HOME'):
        return str(Path(os.environ['JAVA_HOME']) / 'bin' / 'java')
    found = shutil.which('java')
    if found:
        return found
    candidate = root.parent / 'tools' / 'temurin17' / 'bin' / 'java'
    if candidate.exists():
        return str(candidate)
    raise FileNotFoundError('Java not found; set BVN_JAVA or JAVA_HOME or put java on PATH')
# Env first (BVN_JAVA / JAVA_HOME), then PATH, then this round's install
# under ~/workspace/bvn-godot-check/tools/. The old macOS absolute path
# (/Library/Java/.../temurin-17.jdk/...) is intentionally NOT hard-coded any
# more; on macOS set BVN_JAVA or JAVA_HOME.
java=_resolve_java()
subprocess.run([java,'-Djava.awt.headless=true','-jar',str(root/'research/tools/ffdec/ffdec.jar'),'-selectid','9,11,12','-export','sound',str(dest),str(root/'research/release/swf_output/FighterTester.swf')],check=True)
for cid,name in [('9','gameover'),('11','menu_select'),('12','menu_confirm')]:
 files=list(dest.glob(cid+'_*.mp3')) or list(dest.glob(cid+'*.mp3'))
 if not files:raise ValueError(cid)
 shutil.copy2(files[0],root/'godot/assets/audio'/f'{name}.mp3')

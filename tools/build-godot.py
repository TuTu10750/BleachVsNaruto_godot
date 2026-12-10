"""Build the self-contained Godot Mac development application."""
import argparse, os, pathlib, subprocess, sys, shutil
ROOT=pathlib.Path(__file__).resolve().parents[1]
def _resolve(env_vars, path_names, local_rel):
    for var in env_vars:
        value = os.environ.get(var)
        if value:
            return pathlib.Path(value)
    for name in path_names:
        found = shutil.which(name)
        if found:
            return pathlib.Path(found)
    if local_rel is not None:
        candidate = ROOT.parent / 'tools' / local_rel
        if candidate.exists():
            return candidate
    raise FileNotFoundError(
        'Tool not found; set one of %s or put it on PATH' % (env_vars,))
# Env first (BVNGODOT / BVN_JAVA / JAVA_HOME), then PATH, then this round's
# install under ~/workspace/bvn-godot-check/tools/. The old macOS absolute
# paths (/Applications/Godot.app/..., /Library/Java/.../temurin-17.jdk/...)
# are intentionally NOT hard-coded any more; on macOS set BVNGODOT/JAVA_HOME.
def _resolve_java():
    if os.environ.get('BVN_JAVA'):
        return pathlib.Path(os.environ['BVN_JAVA'])
    if os.environ.get('JAVA_HOME'):
        return pathlib.Path(os.environ['JAVA_HOME']) / 'bin' / 'java'
    found = shutil.which('java')
    if found:
        return pathlib.Path(found)
    candidate = ROOT.parent / 'tools' / 'temurin17' / 'bin' / 'java'
    if candidate.exists():
        return candidate
    raise FileNotFoundError(
        'Java not found; set BVN_JAVA or JAVA_HOME or put java on PATH')
GODOT = _resolve(['BVNGODOT'], ['godot', 'Godot_v4.7.2-stable_linux.x86_64'],
                 'Godot_v4.7.2-stable_linux.x86_64')
JAVA = _resolve_java()
parser=argparse.ArgumentParser()
parser.add_argument('--import-assets',action='store_true',help='Regenerate the committed PNG/JSON/audio resources from local 3.4 SWFs')
parser.add_argument('--import-full',action='store_true',help='Import every 3.4 fighter/form, assist, map, UI and combat effect')
args=parser.parse_args()
def run(command):
 result=subprocess.run(list(map(str,command)),cwd=ROOT,capture_output=True,text=True)
 if result.returncode or 'SCRIPT ERROR:' in result.stdout+result.stderr or 'ERROR:' in result.stdout+result.stderr:
  print((result.stdout+result.stderr)[-12000:]);raise RuntimeError('Failed: '+str(command))
 print((result.stdout+result.stderr)[-600:])
if args.import_assets:
 run([JAVA.parent/'javac','-cp',ROOT/'research/tools/ffdec/lib/*','-d',ROOT/'research/tools',ROOT/'tools/RenderSwf.java'])
 run([sys.executable,ROOT/'tools/import_godot_assets.py'])
 for character,cid,portraits in [('ichigo',632,'11,12'),('naruto',662,'6,7')]:
  run([JAVA,'-Djava.awt.headless=true','-cp',str(ROOT/'research/tools')+':'+str(ROOT/'research/tools/ffdec/lib/*'),'RenderSwf',ROOT/'research/convert'/character/'visual.swf',cid,ROOT/'godot/assets'/character/'idle',12])
  run([JAVA,'-Djava.awt.headless=true','-jar',ROOT/'research/tools/ffdec/ffdec.jar','-selectid',portraits,'-export','image',ROOT/'godot/assets'/character/'portraits',ROOT/'research/release/swf_output/assets/fighter/f'{character}.swf'])
 for cid,folder in [(3,'bg'),(6,'map')]:
  run([JAVA,'-Djava.awt.headless=true','-cp',str(ROOT/'research/tools')+':'+str(ROOT/'research/tools')+':'+str(ROOT/'research/tools/ffdec/lib/*'),'RenderSwf',ROOT/'research/release/swf_output/assets/map/KonohaMura.swf',cid,ROOT/'godot/assets/stage'/folder])
 audio=ROOT/'godot/assets/audio';audio.mkdir(exist_ok=True,parents=True)
 for source in (ROOT/'research/release/swf_output/assets/sound').glob('*.mp3'):shutil.copy2(source,audio/source.name)
 shutil.copy2(ROOT/'research/release/swf_output/assets/bgm/naruto.mp3',audio/'bgm.mp3')
 run([sys.executable,ROOT/'tools/import_attacker_events.py'])
 run([sys.executable,ROOT/'tools/finish_godot_import.py'])
if args.import_full:
 run([JAVA.parent/'javac','-cp',ROOT/'research/tools/ffdec/lib/*','-d',ROOT/'research/tools',ROOT/'tools/RenderSwfBatch.java'])
 for tool in ['prepare_full_port.py','import_full_roster.py','import_original_ui.py','bake_ui_screens.py','bake_fight_overlays.py','import_full_maps.py','finish_full_import.py','import_effects.py','import_original_ai.py','finish_ui_font.py','import_menu_sounds.py']:
  run([sys.executable,ROOT/'tools'/tool])
run([GODOT,'--headless','--path',ROOT/'godot','--editor','--import','--quit'])
run([GODOT,'--headless','--path',ROOT/'godot','--script','res://tests/test_battle.gd'])
for test in ['test_full_port.gd','test_modes.gd','test_original_ai.gd']:
 run([GODOT,'--headless','--path',ROOT/'godot','--script','res://tests/'+test])
run([GODOT,'--headless','--path',ROOT/'godot','--export-release','macOS',ROOT/'BleachVsNaruto-Godot.app'])
run(['codesign','--verify','--deep','--strict',ROOT/'BleachVsNaruto-Godot.app'])
print('Built:',ROOT/'BleachVsNaruto-Godot.app')
# CI retry 1 (2026-12-09): no functional change; re-trigger after macOS runner capacity cancellation.
# CI retry 2 (2026-12-09): no functional change; user asked to retry now after macOS runner capacity cancellation (run 4).
# CI retry 3 (2026-12-09): no functional change; re-trigger after macOS runner capacity cancellation (run 6, icon-fix build never started).
# CI retry 4 (2026-12-09): no functional change; re-trigger after macOS runner capacity cancellation.
# CI retry 5 (2026-12-09): no functional change; re-trigger after macOS runner capacity cancellation.
# CI retry 6 (2026-12-09): no functional change; re-trigger after macOS runner capacity cancellation.
# CI retry 7 (2026-12-09): no functional change; re-trigger after macOS runner capacity cancellation.
# CI retry 8 (2026-12-09): no functional change; re-trigger after CODE_SIGN_STYLE=Manual fix.
# CI retry 9 (2026-12-09): no functional change; re-trigger after macOS runner capacity cancellation.
# CI retry 10 (2026-12-09): no functional change; re-trigger after macOS runner capacity cancellation.
# CI retry 11 (2026-12-09): no functional change; re-trigger after macOS runner capacity cancellation.
# CI retry 12 (2026-12-10): no functional change; re-trigger after CODE_SIGN_STYLE=Manual fix.
# CI retry 13 (2026-12-10): no functional change; re-trigger after CODE_SIGN_STYLE=Manual fix.
# CI retry 14 (2026-12-10): no functional change; re-trigger after CODE_SIGN_STYLE=Manual fix.
# CI retry 15 (2026-12-10): no functional change; re-trigger after CODE_SIGN_STYLE=Manual fix.

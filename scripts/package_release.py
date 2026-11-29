#!/usr/bin/env python3
"""Export licensed, offline-playable desktop bundles using installed Godot templates."""
import argparse, hashlib, json, os, plistlib, shutil, subprocess, tempfile, zipfile
from pathlib import Path
from godot_runtime import godot_executable
ROOT=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--platform', choices=['all','Windows','macOS','Linux'], default='all')
p.add_argument('--output',type=Path,default=ROOT/'build')
a=p.parse_args();out=a.output.resolve();out.mkdir(parents=True,exist_ok=True)
version='0.9.0'
readme=f'''Ai Bay / 有栖·AI摸鱼岛 v{version}

打开 / Open
Windows: 双击 Ai Bay.exe。SmartScreen: 更多信息 → 仍要运行。
Windows: Double-click Ai Bay.exe. SmartScreen: More info → Run anyway.
macOS: 解压后右键 Ai Bay.app → 打开（未公证，ad-hoc签名）。
macOS: Extract, then right-click Ai Bay.app → Open (ad-hoc signed, not notarized).
Linux: 双击 Ai Bay.x86_64；必要时 chmod +x 'Ai Bay.x86_64'。
Linux: Double-click Ai Bay.x86_64; if needed, chmod +x 'Ai Bay.x86_64'.

不接 AI 也能完整游玩；本地玩法不需要 Python。
The full game works offline without AI or Python.
打开「我的 AI」，选来源和居民，测试连接后点「住进来」。
Codex 和 Claude Code 需要本机 CLI 和 Python 3.8 或更新版本；Claude 需先在终端登录。
Open My AI, pick a source and resident, test the connection, then select Move In.
Codex and Claude Code need the local CLI and Python 3.8 or newer; sign into Claude in a terminal first.

存档 / Saves (same application name 有栖 as the development version)
macOS: ~/Library/Application Support/Godot/app_userdata/有栖/
Windows: %APPDATA%/Godot/app_userdata/有栖/
Linux: ~/.local/share/godot/app_userdata/有栖/
若设置 HABITAT_DATA_DIR，则沿用其指定目录。不会重置旧进度。
HABITAT_DATA_DIR overrides the save location. Existing progress is preserved.

https://github.com/MercuryKing20X/kinabode
抖音 / Douyin: MercuryFantasy
See LICENSE, CREDITS.md and font licenses.
'''
# These exact canonical documents are read through FileAccess inside the PCK.
for name in ['about.md','about.en.md']:
 dest=ROOT/'godot/content/about'/name;dest.parent.mkdir(exist_ok=True);shutil.copy2(ROOT/'docs'/name,dest)
records=[]
for preset,slug,exe in [('Windows','windows','Ai Bay.exe'),('macOS','macos','Ai Bay.zip'),('Linux','linux','Ai Bay.x86_64')]:
 if a.platform not in ['all',preset]:continue
 folder=out/slug
 if folder.exists():shutil.rmtree(folder)
 folder.mkdir()
 command=[godot_executable(),'--headless','--audio-driver','Dummy','--rendering-method','gl_compatibility','--rendering-driver','opengl3','--path',str(ROOT/'godot'),'--export-release',preset,str(folder/exe)]
 bundled=ROOT/'godot/content/release/island_thinker.py'
 bundled.parent.mkdir(exist_ok=True)
 with bundled.open('xb') as helper:
  try:
   helper.write((ROOT/'scripts/island_thinker.py').read_bytes())
   helper.flush()
   subprocess.run(command,check=True)
  finally:
   bundled.unlink()
 if preset=='macOS':
  with zipfile.ZipFile(folder/exe) as z:
   for item in z.infolist():
    target=folder/item.filename
    if item.is_dir():target.mkdir(parents=True,exist_ok=True);continue
    target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(z.read(item));mode=item.external_attr>>16
    if mode:target.chmod(mode)
  (folder/exe).unlink()
  apps=list(folder.glob('*.app'))
  if len(apps)!=1:raise RuntimeError('Expected one macOS app')
  app=apps[0]
  if app.name!='Ai Bay.app':app=app.rename(folder/'Ai Bay.app')
  info=app/'Contents/Info.plist'
  with info.open('rb') as f:metadata=plistlib.load(f)
  metadata.update(CFBundleDisplayName='Ai Bay',CFBundleName='Ai Bay')
  with info.open('wb') as f:plistlib.dump(metadata,f)
  # Official Rust dependency panic strings include the CI runner's home path.
  # Replace only that exact prefix with an equal-length neutral build path;
  # offsets and executable instructions stay unchanged. Never edit templates.
  for binary in (app/'Contents/MacOS').iterdir():
   data=binary.read_bytes();old=b'/' + b'Users/runner/';new=b'/build/runner/'
   assert len(old)==len(new)
   count=data.count(old);binary.write_bytes(data.replace(old,new));binary.chmod(0o755)
   print('Neutralized official CI diagnostic path prefixes:',count,flush=True)
  subprocess.run(['codesign','--force','--deep','--sign','-',str(app)],check=True)
 elif preset=='Linux':(folder/exe).chmod(0o755)
 for name in ['LICENSE','CREDITS.md']:shutil.copy2(ROOT/name,folder/name)
 for source in (ROOT/'godot/assets/fonts').glob('*OFL*'):shutil.copy2(source,folder/source.name)
 (folder/'README.txt').write_text(readme,encoding='utf-8')
 archive=out/f'Ai-Bay-v{version}-{slug}.zip'
 with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
  for file in sorted(folder.rglob('*')):
   if file.is_file():z.write(file,file.relative_to(folder))
 records.append({'platform':preset,'file':archive.name,'bytes':archive.stat().st_size,'sha256':hashlib.sha256(archive.read_bytes()).hexdigest()})
(out/'packages.json').write_text(json.dumps(records,indent=2)+'\n');print(json.dumps(records,indent=2))

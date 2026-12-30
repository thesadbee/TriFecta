from pathlib import Path
import os,subprocess,tempfile
BASE=Path(__file__).resolve().parents[1]
SHIM='''#!/usr/bin/env python3
from pathlib import Path
import os,re,sys
p=Path(os.environ['CASE_DIR']);name=Path(sys.argv[0]).name;args=sys.argv[1:];scenario=os.environ['SCENARIO'];gui=os.environ.get('TEST_GUI','0')
with (p/'events').open('a') as f:f.write(name+' '+gui+' '+' '.join(args)+'\\n')
if name=='stat':print('root' if scenario=='no-user' else 'testuser')
elif name=='id':print('501')
elif name=='dscl':
 if scenario=='missing-home':sys.exit(1)
 print('NFSHomeDirectory: '+str(p/'home'))
elif name=='ps':print('502' if scenario=='other-user' else '501')
elif name=='shasum':print(('0'*64 if scenario=='archive-error' else 'a'*64)+' '+args[-1])
elif name=='tar':
 assert args[0]=='-xpf'
 if scenario=='extract-error':sys.exit(1)
 (Path(args[-1])/'Squirrel.app').mkdir()
elif name=='rsync':
 assert args[:2]==['-aEc','--delete-after']
 assert args[-1]==str(p/'Squirrel.app')+'/'
 if scenario=='copy-error':sys.exit(1)
elif name=='codesign':
 if scenario=='signature-error' or (scenario=='installed-signature-error' and args[-1]==str(p/'Squirrel.app')):sys.exit(1)
elif name=='pgrep':
 if scenario in ['other-user','own-running']:print('12345')
 elif scenario in ['settings-timeout','pet-timeout']:
  assert args[:3]==['-u','501','-x']
  target='TriFectaSettings' if scenario=='settings-timeout' else 'TriFectaPet'
  sys.exit(0 if re.fullmatch(args[-1],target) else 1)
 else:sys.exit(0 if scenario=='quit-timeout' else 1)
elif name=='launchctl':
 if scenario=='no-gui':sys.exit(1)
 os.execv(args[2],args[2:])
elif name=='sudo':
 os.environ['TEST_GUI']='1';start=3 if args[2]=='-H' else 2;os.execv(args[start],args[start:])
elif name=='Squirrel':
 if args==['--register-input-source']:
  assert gui=='0'
  if scenario=='register-error':sys.exit(1)
 elif args==['--quit-for-update']:
  assert gui=='1'
  if scenario=='quit-error':sys.exit(1)
 elif args==['--build']:
  assert gui=='1'
  if scenario!='missing-home':assert (p/'home/Library/Rime/luna_pinyin.custom.yaml').read_text()=='fuzz/^n/l/\\n'
  if scenario=='build-error':sys.exit(1)
 elif args==['--enable-input-source']:
  assert gui=='1'
  if scenario=='enable-error':sys.exit(1)
 elif args==['--check-registration']:
  assert gui=='1'
  f=p/'checks';n=int(f.read_text())+1 if f.exists() else 1;f.write_text(str(n))
  if scenario=='unstable' or (scenario=='stale-once' and n==1):sys.exit(1)
 else:sys.exit(2)
'''
scenarios=['missing-home','normal','stale-once','no-user','archive-error','extract-error','signature-error','installed-signature-error','copy-error','no-gui','quit-error','quit-timeout','settings-timeout','pet-timeout','build-error','register-error','enable-error','unstable']
for case in scenarios:
 with tempfile.TemporaryDirectory(prefix='postquit-check-') as tmp:
  p=Path(tmp);commands=p/'commands';commands.mkdir()
  names=['stat','id','dscl','shasum','tar','rsync','codesign','pgrep','launchctl','sudo','open','sleep']
  for name in names:
   f=commands/name;f.write_text(SHIM);f.chmod(0o755)
  app=p/'Squirrel.app';exe=app/'Contents/MacOS/Squirrel';exe.parent.mkdir(parents=True);(app/'Contents/SharedSupport').mkdir();exe.write_text(SHIM);exe.chmod(0o755)
  (p/'Squirrel.tar.sha256').write_text('a'*64+'\n')
  data=p/'home/Library/Rime';data.mkdir(parents=True)
  (data/'luna_pinyin.custom.yaml').write_text('derive/^n/l/\n')
  source=(BASE/'scripts/postinstall').read_text()
  for forbidden in ['pkill', 'imklaunchagent', 'TextInputMenuAgent', '${DSTROOT', '--refresh-input-sources']:
   assert forbidden not in source
  source=source.replace('/Library/Input Methods/Squirrel.app',str(app)).replace('/Library/Input Methods',str(p))
  for name in names:
   for prefix in ['/usr/bin/','/bin/']:source=source.replace(prefix+name,str(commands/name))
  script=p/'postinstall';script.write_text(source)
  r=subprocess.run(['/bin/bash',str(script)],env={**os.environ,'CASE_DIR':tmp,'SCENARIO':case,'DSTROOT':'/'},capture_output=True,text=True,timeout=15)
  lines=(p/'events').read_text().splitlines()
  success=case in ['normal','stale-once','no-user','missing-home'];assert (r.returncode==0)==success,(case,r.stderr,lines)
  if case in ['normal','stale-once']:
   assert (data/'luna_pinyin.custom.yaml').read_text()=='fuzz/^n/l/\n'
   assert next(i for i,l in enumerate(lines) if l.startswith('tar ')) < lines.index('Squirrel 1 --quit-for-update') < lines.index('Squirrel 1 --build') < lines.index('Squirrel 0 --register-input-source') < lines.index('Squirrel 1 --enable-input-source')
   assert next(i for i,l in enumerate(lines) if l.startswith('rsync ')) < lines.index('Squirrel 1 --quit-for-update')
   assert sum(l=='Squirrel 1 --check-registration' for l in lines)==(10 if case=='normal' else 11)
  if case in ['archive-error','extract-error','signature-error','installed-signature-error','copy-error']:assert not any('Squirrel 1 --quit-for-update'==l for l in lines)
  if case in ['quit-timeout','settings-timeout','pet-timeout']:
   assert not any(l in ['Squirrel 1 --build','Squirrel 0 --register-input-source','Squirrel 1 --enable-input-source'] for l in lines)
   assert (data/'luna_pinyin.custom.yaml').read_text()=='derive/^n/l/\n'
  assert not any('Squirrel 1 --register-input-source'==l for l in lines)
  for line in lines:
   if line.startswith('tar '):assert not Path(line.split()[-1]).exists(),'Staging directory leaked'
  print('PASS',case)
pre=(BASE/'scripts/preinstall').read_text()
assert '--quit' not in pre and 'pkill' not in pre and 'other login session' in pre
print(f'{len(scenarios)} postinstall cases and preinstall lifecycle guard passed; no real installation or input-source API calls')

for case in ['missing-home','normal','no-user','other-user','own-running','historical-user','wrong-volume','symlink']:
 with tempfile.TemporaryDirectory(prefix='trifecta-preinstall-') as tmp:
  p=Path(tmp);commands=p/'commands';commands.mkdir()
  for name in ['stat','id','ps','pgrep','dscl','sudo']:
   f=commands/name;f.write_text(SHIM);f.chmod(0o755)
  app=p/'Squirrel.app'
  data=p/'home/Library/Rime'
  if case=='own-running':app.mkdir()
  if case=='historical-user':
   data.mkdir(parents=True);(data/'default.custom.yaml').write_text('preserve')
  if case=='symlink':app.symlink_to(p/'outside')
  source=(BASE/'scripts/preinstall').read_text().replace('/Library/Input Methods/Squirrel.app',str(app)).replace('/Library/Input Methods',str(p))
  for name in ['stat','id','ps','pgrep','dscl','sudo']:
   for prefix in ['/usr/bin/','/bin/']:source=source.replace(prefix+name,str(commands/name))
  script=p/'preinstall';script.write_text(source)
  r=subprocess.run(['bash',str(script),'test.pkg','/', '/Volumes/other' if case=='wrong-volume' else '/'],env={**os.environ,'CASE_DIR':tmp,'SCENARIO':case,'DSTROOT':'/'},capture_output=True,text=True)
  assert (r.returncode==0)==(case in ['normal','no-user','own-running','historical-user','missing-home']),(case,r.stderr)
  if case=='normal':assert (data/'.trifecta_onboarding_pending').exists()
  if case in ['own-running','historical-user']:assert (data/'.trifecta_onboarding_done').exists() and not (data/'.trifecta_onboarding_pending').exists()
  if case=='historical-user':assert (data/'default.custom.yaml').read_text()=='preserve'
  if case=='missing-home':assert not data.exists()
  print('PASS preinstall',case)

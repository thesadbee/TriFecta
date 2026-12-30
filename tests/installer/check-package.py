"""Exercise real packaging and postinstall's file-copy phase in disposable directories."""
from pathlib import Path
import hashlib
import os
import plistlib
import subprocess
import tarfile
import tempfile
import xml.etree.ElementTree as ET

REPO = Path(__file__).resolve().parents[2]

def run(*args, **kwargs):
    return subprocess.run(args, check=True, capture_output=True, text=True, **kwargs).stdout

with tempfile.TemporaryDirectory(prefix='trifecta-package-test-') as directory:
    work = Path(directory)
    c = work/'fixture.c'
    c.write_text('#include <stdio.h>\n#include <string.h>\n#include <unistd.h>\n'
                 'int main(int n,char **a){puts(VERSION);fflush(stdout);'
                 'if(n>1 && !strcmp(a[1],"--hold"))while(1)pause();return 0;}\n')
    apps = []
    for version in ('1', '2'):
        app = work/('v'+version)/'Squirrel.app'
        contents = app/'Contents'
        (contents/'MacOS').mkdir(parents=True)
        (contents/'Resources').mkdir()
        (contents/'Info.plist').write_bytes(plistlib.dumps({
            'CFBundleIdentifier': 'im.rime.inputmethod.Squirrel', 'CFBundleVersion': version,
            'CFBundleExecutable': 'Squirrel', 'CFBundlePackageType': 'APPL'}))
        run('xcrun', 'clang', '-DVERSION="'+version+'"', str(c), '-o', str(contents/'MacOS/Squirrel'))
        (contents/'Resources/common.txt').write_text('version '+version)
        run('/usr/bin/xattr', '-w', 'com.trifecta.fixture', version, str(contents/'Resources/common.txt'))
        (contents/'Resources/current').symlink_to('common.txt')
        if version == '1':
            (contents/'Resources/obsolete').mkdir()
            (contents/'Resources/obsolete/old.txt').write_text('old')
            (contents/'Resources/old-name.txt').write_text('renamed')
        else:
            (contents/'Resources/new-name.txt').write_text('new')
        run('/usr/bin/codesign', '--force', '--sign', '-', str(app))
        apps.append(app)
    env = {**os.environ, 'DSTROOT': '/'}
    env.pop('DEV_ID', None)
    package = work/'test.pkg'
    run('bash', str(REPO/'scripts/package-installer.sh'), str(apps[1]), str(package), env=env)
    expanded = work/'expanded'
    run('/usr/sbin/pkgutil', '--expand-full', str(package), str(expanded))
    info = ET.parse(expanded/'PackageInfo').getroot()
    assert info.attrib['identifier'] == 'im.rime.inputmethod.Squirrel'
    assert info.attrib['version'] == '2'
    payload = info.find('payload')
    assert payload is None or int(payload.attrib['numberOfFiles']) == 0
    scripts = expanded/'Scripts'
    for name in ('preinstall', 'postinstall'):
        assert (scripts/name).read_bytes() == (REPO/'scripts'/name).read_bytes()
    archive = scripts/'Squirrel.tar'
    assert hashlib.sha256(archive.read_bytes()).hexdigest() == (scripts/'Squirrel.tar.sha256').read_text().strip()
    with tarfile.open(archive) as data:
        assert all(member.uid == 0 and member.gid == 0 for member in data)
    assert not (scripts/'input-source-control').exists()
    source = (scripts/'postinstall').read_text()
    prefix = source[:source.index('login_user=')]
    assert '--quit' not in prefix and '--register-input-source' not in prefix
    target = work/'installed/Squirrel.app'
    target.parent.mkdir()
    run('/usr/bin/ditto', str(apps[0]), str(target))
    sentinel = target.parent/'user-data.txt'
    sentinel.write_text('user data stays outside the bundle')
    inode = target.stat().st_ino
    process = subprocess.Popen([str(target/'Contents/MacOS/Squirrel'), '--hold'], stdout=subprocess.PIPE, text=True)
    assert process.stdout.readline().strip() == '1'
    def copy_phase(destination):
        script = scripts/'copy-test'
        script.write_text(prefix.replace('/Library/Input Methods/Squirrel.app', str(destination))
                          .replace('/Library/Input Methods', str(destination.parent)))
        return subprocess.run(['bash', str(script)], env=env, capture_output=True, text=True)
    try:
        result = copy_phase(target)
        assert result.returncode == 0, result.stderr
        assert target.stat().st_ino == inode and process.poll() is None
        assert not (target/'Contents/Resources/obsolete').exists()
        assert not (target/'Contents/Resources/old-name.txt').exists()
        assert (target/'Contents/Resources/new-name.txt').read_text() == 'new'
        assert (target/'Contents/Resources/current').is_symlink()
        assert run('/usr/bin/xattr', '-p', 'com.trifecta.fixture', str(target/'Contents/Resources/common.txt')).strip() == '2'
        assert run(str(target/'Contents/MacOS/Squirrel')).strip() == '2'
        run('/usr/bin/codesign', '--verify', '--deep', '--strict', str(target))
        assert sentinel.read_text() == 'user data stays outside the bundle'
        fresh = work/'first-install/Squirrel.app'
        result = copy_phase(fresh)
        assert result.returncode == 0, result.stderr
        run('/usr/bin/codesign', '--verify', '--deep', '--strict', str(fresh))
        link = work/'link/Squirrel.app'
        link.parent.mkdir()
        link.symlink_to(target, target_is_directory=True)
        assert copy_phase(link).returncode != 0
        assert link.is_symlink()
        print('PASS real script-only package, signed obsolete-file cleanup, first-install files, symlink rejection')
    finally:
        process.terminate()
        process.wait(timeout=5)

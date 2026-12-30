#!/usr/bin/env python3
"""Exercise the installer CLI with in-memory Carbon API replacements only."""
from pathlib import Path
import re
import subprocess
import tempfile

repo = Path(__file__).resolve().parents[2]
source = (repo / 'sources/InputSource.swift').read_text()
# These calls bypass the public TIS state transition and triggered cache loss.
for forbidden in ('CFNotificationCenterPostNotification', 'AppleInputSourcesInUIOrderPasteboard',
                  'AppleEnabledThirdPartyInputSources'):
    assert forbidden not in source, f'Unsafe registration side effect remains: {forbidden}'
api_names = ('TISCreateInputSourceList', 'TISGetInputSourceProperty', 'TISRegisterInputSource',
             'TISEnableInputSource', 'TISDisableInputSource', 'TISSelectInputSource',
             'TISCopyCurrentKeyboardInputSource')
for name in api_names:
    source = re.sub(r'\b' + name + r'\b', 'Test' + name, source)
main = (repo / 'sources/Main.swift').read_text()
quit_commands = main[main.index('        case "--quit"'):main.index('        case "--reload"')]
quit_commands = quit_commands.replace('NSRunningApplication', 'MockRunningApplication').replace('Bundle.main.bundleIdentifier!', 'parentID')
commands = quit_commands + main[main.index('        case "--register-input-source"'):main.index('        case "--build"')]
with tempfile.TemporaryDirectory(prefix='trifecta-input-source-') as tmp:
    work = Path(tmp)
    (work / 'InputSource.swift').write_text(source)
    (work / 'main.swift').write_text((Path(__file__).parent / 'main.swift').read_text() +
        '\nlet handled = autoreleasepool {\nlet installer = SquirrelInstaller()\n'
        'let args = CommandLine.arguments\nswitch args[1] {\n' + commands +
        '\ndefault: return false\n}\n}\nexit(handled ? 0 : 2)\n')
    subprocess.run(['xcrun', 'swiftc', str(Path(__file__).parent / 'Stubs.swift'),
                    str(work / 'InputSource.swift'), str(work / 'main.swift'),
                    '-o', str(work / 'scenarios')], check=True)
    cases = [
        ('already-enabled', ['--quit'], 0, ['quit im.rime.inputmethod.Squirrel']),
        ('already-enabled', ['--quit-for-update'], 0,
         ['quit im.rime.inputmethod.Squirrel', 'quit im.rime.inputmethod.Squirrel.settings', 'quit im.rime.inputmethod.Squirrel.pet']),
        ('already-enabled', ['--check-registration'], 0, []),
        ('missing-source', ['--check-registration'], 1, []),
        ('partial-registration', ['--check-registration'], 1, []),
        ('registration-error', ['--register-input-source'], 1, ['register']),
        ('already-enabled', ['--register-input-source'], 0, ['register']),
        ('stale-enabled', ['--enable-input-source'], 0, ['enable parent', 'enable Hans']),
        ('parent-disabled', ['--enable-input-source'], 0, ['enable parent', 'enable Hans']),
        ('enable-error', ['--enable-input-source'], 1, ['enable parent']),
        ('missing-source', ['--enable-input-source'], 1, []),
        ('not-visible-after-enable', ['--enable-input-source'], 1, ['enable Hans']),
        ('preserve-hant', ['--enable-input-source'], 0, []),
        ('already-enabled', ['--enable-input-source'], 0, []),
        ('disable-error', ['--disable-input-source'], 1, ['disable Hans']),
        ('select-error', ['--select-input-source'], 1, ['select Hans']),
        ('already-enabled', ['--enable-input-source', 'typo'], 1, []),
        ('already-enabled', ['--disable-input-source', 'typo'], 1, []),
        ('already-enabled', ['--select-input-source', 'typo'], 1, []),
    ]
    import os
    for scenario, args, status, calls in cases:
        result = subprocess.run([str(work / 'scenarios'), *args], capture_output=True, text=True,
                                env={**os.environ, 'SCENARIO': scenario})
        actual_calls = [line[5:] for line in result.stdout.splitlines() if line.startswith('CALL ')]
        assert result.returncode == status, (scenario, args, result.returncode, result.stderr)
        assert actual_calls == calls, (scenario, args, actual_calls, calls)
        print('PASS', scenario, *args)
print(f'{len(cases)} input-source CLI checks passed; no system input sources were changed.')

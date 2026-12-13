#!/usr/bin/env python3
import argparse
import json
import os
import plistlib
import re
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('app', type=Path)
parser.add_argument('--arch', choices=['arm64', 'x86_64'])
parser.add_argument('--structural', action='store_true', help='Do not execute a cross-built binary')
args = parser.parse_args()
app = args.app.resolve()
root = Path(__file__).resolve().parents[1]
info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
binary = app / 'Contents/MacOS/Thimlet'
catalog = json.loads((app / 'Contents/Resources/service-catalog.json').read_text())
assert info['CFBundleExecutable'] == binary.name
assert os.access(binary, os.X_OK), 'Executable mode was lost'
assert info['CFBundleShortVersionString'] == (root / 'VERSION').read_text().strip()
assert info['CFBundleVersion'] == (root / 'BUILD_NUMBER').read_text().strip()
assert info['CFBundleDisplayName'] == 'Thimlet' and info['CFBundleName'] == 'Thimlet'
assert info['LSMinimumSystemVersion'] == '14.0'
assert (app / 'Contents/Resources/LICENSE').read_bytes() == (root / 'LICENSE').read_bytes()
assert (app / 'Contents/Resources/NOTICE').read_bytes() == (root / 'NOTICE').read_bytes()
assert (app / 'Contents/Resources/LICENSE-FAQ.md').read_bytes() == (root / 'LICENSE-FAQ.md').read_bytes()
assert (app / 'Contents/Resources/Sparkle-LICENSE.txt').read_bytes() == (root / 'docs/Sparkle-LICENSE.txt').read_bytes()
updates = json.loads((root / 'updates/config.json').read_text())
assert info['SUPublicEDKey'] == updates['publicKey']
if args.arch:
    assert info['SUFeedURL'] == updates['feedBaseURL'].rstrip('/') + '/appcast-' + args.arch + '.xml'
assert info['SUVerifyUpdateBeforeExtraction'] and info['SURequireSignedFeed']
assert info['SUSignedFeedFailureExpirationInterval'] == 0
assert not any(info[k] for k in ['SUEnableAutomaticChecks', 'SUAutomaticallyUpdate', 'SUAllowsAutomaticUpdates', 'SUEnableSystemProfiling'])
framework = app / 'Contents/Frameworks/Sparkle.framework'
assert plistlib.loads((framework / 'Resources/Info.plist').read_bytes())['CFBundleShortVersionString'] == '2.10.1'
assert (framework / 'Sparkle').is_symlink()
dependencies = subprocess.check_output(['otool', '-L', str(binary)], text=True)
assert '@rpath/Sparkle.framework/Versions/B/Sparkle' in dependencies
assert not any(line.strip().startswith(('/Users/', '/private/tmp/', '/tmp/')) for line in dependencies.splitlines()[1:])
if args.arch:
    assert subprocess.check_output(['lipo', '-archs', str(binary)], text=True).strip() == args.arch
    for rel in ['Versions/B/Sparkle',
                'Versions/B/Autoupdate',
                'Versions/B/Updater.app/Contents/MacOS/Updater',
                'Versions/B/XPCServices/Downloader.xpc/Contents/MacOS/Downloader',
                'Versions/B/XPCServices/Installer.xpc/Contents/MacOS/Installer']:
        helper = framework / rel
        assert helper.is_file(), f'Missing Sparkle helper: {rel}'
        assert subprocess.check_output(['lipo', '-archs', str(helper)], text=True).strip() == args.arch, f'Sparkle helper {rel} arch mismatch'
load_commands = subprocess.check_output(['vtool', '-show-build', str(binary)], text=True)
assert re.findall(r'\bminos\s+(\S+)', load_commands) == ['14.0'], 'Binary deployment floor differs from macOS 14'
if expected_sdk := os.environ.get('THIMLET_EXPECTED_SDK'):
    built_sdk = re.findall(r'^\s*sdk\s+(\S+)', load_commands, re.MULTILINE)
    assert built_sdk == [expected_sdk], f'Expected SDK {expected_sdk!r}, found {built_sdk!r} in {load_commands}'
    print(f'PASS: built with macOS SDK {expected_sdk}, minimum macOS 14.0')
services = info['NSServices']
assert len(catalog) == 36 and len(services) == 36
assert len({s['id'] for s in catalog}) == 36
assert {s['NSUserData'] for s in services} == {s['id'] for s in catalog}
assert all(s['NSMessage'] == 'perform' and s['NSPortName'] == 'PersonalBoost' for s in services)
for action in ['openURLs', 'copyURLs']:
    service = next(s for s in services if s['NSUserData'] == action)
    assert 'public.utf8-plain-text' in service['NSSendTypes']
    assert 'public.file-url' in service['NSSendTypes']
    assert 'public.text' in service['NSSendFileTypes']
assert info['CFBundleIdentifier'] == 'local.allen.PersonalBoost'
if not args.structural:
    assert json.loads(subprocess.check_output([str(binary), '--list-services'])) == catalog
    startup = json.loads(subprocess.check_output([str(binary), '--check-preferences']))
    assert startup['initialized'] is True and startup['bundleIdentifier'] == 'local.allen.PersonalBoost'
    assert {s['id'] for s in startup['states']} == {'hiddenFiles', 'dockDelay', 'screenshotMarkup', 'hideMessages'}
assert (app / 'Contents/Resources/AppIcon.icns').stat().st_size > 0
subprocess.run(['codesign', '--verify', '--deep', '--strict', str(app)], check=True)
signature = subprocess.run(['codesign', '-d', '-v', str(app)], capture_output=True, text=True, check=True)
if re.search(r'flags=.*\(.*runtime.*\)', signature.stderr):
    entitlements = subprocess.check_output(['codesign', '-d', '--entitlements', ':-', str(app)], stderr=subprocess.DEVNULL)
    assert plistlib.loads(entitlements).get('com.apple.security.automation.apple-events') is True, 'Hardened runtime must permit Finder Automation'

mode = 'structural cross-build' if args.structural else 'native executable'
print(f'PASS: {mode}, version, license, 36 Services, input contracts, CPU, modes, icon, signature')

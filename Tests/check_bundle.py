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
binary = app / 'Contents/MacOS/PersonalBoost'
catalog = json.loads((app / 'Contents/Resources/service-catalog.json').read_text())
assert os.access(binary, os.X_OK), 'Executable mode was lost'
assert info['CFBundleShortVersionString'] == (root / 'VERSION').read_text().strip()
assert info['CFBundleVersion'] == info['CFBundleShortVersionString']
assert info['LSMinimumSystemVersion'] == '14.0'
assert (app / 'Contents/Resources/LICENSE').read_bytes() == (root / 'LICENSE').read_bytes()
assert (app / 'Contents/Resources/LICENSE-FAQ.md').read_bytes() == (root / 'LICENSE-FAQ.md').read_bytes()
if args.arch:
    assert subprocess.check_output(['lipo', '-archs', str(binary)], text=True).strip() == args.arch
load_commands = subprocess.check_output(['vtool', '-show-build', str(binary)], text=True)
assert re.findall(r'\bminos\s+(\S+)', load_commands) == ['14.0'], 'Binary deployment floor differs from macOS 14'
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
subprocess.run(['codesign', '--verify', '--strict', str(app)], check=True)
signature = subprocess.run(['codesign', '-d', '-v', str(app)], capture_output=True, text=True, check=True)
if re.search(r'flags=.*\(.*runtime.*\)', signature.stderr):
    entitlements = subprocess.check_output(['codesign', '-d', '--entitlements', ':-', str(app)], stderr=subprocess.DEVNULL)
    assert plistlib.loads(entitlements).get('com.apple.security.automation.apple-events') is True, 'Hardened runtime must permit Finder Automation'

mode = 'structural cross-build' if args.structural else 'native executable'
print(f'PASS: {mode}, version, license, 36 Services, input contracts, CPU, modes, icon, signature')

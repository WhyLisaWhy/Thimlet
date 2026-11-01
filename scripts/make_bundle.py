#!/usr/bin/env python3
import argparse
import json
import plistlib
import re
import base64
import platform
from urllib.parse import urlparse
from pathlib import Path
import shutil
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--executable', required=True, type=Path)
parser.add_argument('--output', required=True, type=Path)
parser.add_argument('--catalog', type=Path, help='Catalog from a native build when packaging another CPU architecture')
parser.add_argument('--arch', choices=['arm64', 'x86_64'], default=platform.machine())
parser.add_argument('--framework', type=Path, help='Pinned Sparkle.framework from SwiftPM artifacts')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
version = (root / 'VERSION').read_text().strip()
if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version):
    raise SystemExit('VERSION must contain three numeric components')
build_number = (root / 'BUILD_NUMBER').read_text().strip()
if not re.fullmatch(r'[1-9][0-9]*', build_number):
    raise SystemExit('BUILD_NUMBER must be a positive integer')
catalog = json.loads(args.catalog.read_text() if args.catalog else subprocess.check_output([str(args.executable.resolve()), '--list-services']))
assert len(catalog) == 36 and len({x['id'] for x in catalog}) == 36
app = args.output.resolve()
(app / 'Contents/MacOS').mkdir(parents=True, exist_ok=True)
(app / 'Contents/Resources').mkdir(parents=True, exist_ok=True)
shutil.copyfile(args.executable, app / 'Contents/MacOS/PersonalBoost')
(app / 'Contents/MacOS/PersonalBoost').chmod(0o755)
shutil.copyfile(root / 'LICENSE', app / 'Contents/Resources/LICENSE')
shutil.copyfile(root / 'NOTICE', app / 'Contents/Resources/NOTICE')
shutil.copyfile(root / 'LICENSE-FAQ.md', app / 'Contents/Resources/LICENSE-FAQ.md')
shutil.copyfile(root / 'docs/Sparkle-LICENSE.txt', app / 'Contents/Resources/Sparkle-LICENSE.txt')
if args.framework:
    shutil.copytree(args.framework, app / 'Contents/Frameworks/Sparkle.framework', symlinks=True)
updates = json.loads((root / 'updates/config.json').read_text())
if len(base64.b64decode(updates['publicKey'], validate=True)) != 32:
    raise SystemExit('Update signing public key must be 32 bytes')
for field in ['feedBaseURL', 'releasesURL']:
    url = urlparse(updates[field])
    if url.scheme != 'https' or not url.hostname or url.username or url.password or url.query or url.fragment:
        raise SystemExit('Update endpoints must be HTTPS URLs without credentials, queries or fragments')
(app / 'Contents/Resources/service-catalog.json').write_text(json.dumps(catalog, indent=2) + '\n')
finder_only = {'invertSelectionInFinder', 'toggleHiddenFilesInFinder', 'newTextFileInFinder', 'newFolderInside', 'flattenFolder', 'combineContentsOfFolders', 'showSymlinkOriginal', 'openInTerminal'}
services = []
for action in catalog:
    text = action['id'] in {'openURLs', 'copyURLs'}
    record = {
        'NSMenuItem': {'default': 'Thimlet/' + action['title']},
        'NSMessage': 'perform', 'NSUserData': action['id'], 'NSPortName': 'PersonalBoost',
        'NSServiceDescription': action['title'] + ' using Thimlet.',
        'NSTimeout': '120000',
        'NSSendTypes': ['public.utf8-plain-text', 'public.file-url', 'NSFilenamesPboardType'] if text else ['public.file-url', 'NSFilenamesPboardType']
    }
    record['NSSendFileTypes'] = ['public.text'] if text else ['public.item']
    if action['id'] in finder_only:
        record['NSRequiredContext'] = {'NSApplicationIdentifier': 'com.apple.finder', 'NSServiceCategory': 'General'}
    services.append(record)
info = {
    'CFBundleIdentifier': 'local.allen.PersonalBoost', 'CFBundleName': 'Thimlet',
    'CFBundleDisplayName': 'Thimlet', 'CFBundleExecutable': 'PersonalBoost',
    'CFBundlePackageType': 'APPL', 'CFBundleShortVersionString': version, 'CFBundleVersion': build_number,
    'CFBundleInfoDictionaryVersion': '6.0', 'LSMinimumSystemVersion': '14.0',
    'LSUIElement': True, 'NSPrincipalClass': 'NSApplication',
    'NSHighResolutionCapable': True,
    'NSAppleEventsUsageDescription': 'Thimlet uses Finder Automation to create files and perform the Finder actions you request.',
    'NSDesktopFolderUsageDescription': 'Thimlet watches the screenshots folder you choose for new screenshots.',
    'NSDocumentsFolderUsageDescription': 'Thimlet accesses only the files and folders you choose for its file actions.',
    'NSDownloadsFolderUsageDescription': 'Thimlet accesses only the files and folders you choose for its file actions.',
    'NSServices': services,
    'SUFeedURL': updates['feedBaseURL'].rstrip('/') + '/appcast-' + args.arch + '.xml',
    'SUPublicEDKey': updates['publicKey'],
    'SUEnableAutomaticChecks': False,
    'SUAutomaticallyUpdate': False,
    'SUAllowsAutomaticUpdates': False,
    'SUEnableSystemProfiling': False,
    'SUVerifyUpdateBeforeExtraction': True,
    'SURequireSignedFeed': True,
    'SUSignedFeedFailureExpirationInterval': 0,
    'SUShowReleaseNotes': False,
    'PBReleasesURL': updates['releasesURL'],
}
if (app / 'Contents/Resources/AppIcon.icns').exists():
    info['CFBundleIconFile'] = 'AppIcon'
with (app / 'Contents/Info.plist').open('wb') as f:
    plistlib.dump(info, f, sort_keys=True)
# Finder/cloud metadata may be inherited in Documents. Strip only the two
# generated-bundle attributes that Apple's signer explicitly refuses.
for attribute in ['com.apple.FinderInfo', 'com.apple.ResourceFork']:
    # xattr's recursive delete reports absent attributes for unrelated members;
    # codesign below is the authoritative check of the completed bundle.
    subprocess.run(['/usr/bin/xattr', '-dr', attribute, str(app)], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
print(f'Bundled {app} with {len(services)} Services')

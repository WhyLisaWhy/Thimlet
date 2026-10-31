#!/usr/bin/env python3
import argparse
import json
import plistlib
import re
from pathlib import Path
import shutil
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument('--executable', required=True, type=Path)
parser.add_argument('--output', required=True, type=Path)
parser.add_argument('--catalog', type=Path, help='Catalog from a native build when packaging another CPU architecture')
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
version = (root / 'VERSION').read_text().strip()
if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version):
    raise SystemExit('VERSION must contain three numeric components')
catalog = json.loads(args.catalog.read_text() if args.catalog else subprocess.check_output([str(args.executable.resolve()), '--list-services']))
assert len(catalog) == 36 and len({x['id'] for x in catalog}) == 36
app = args.output.resolve()
(app / 'Contents/MacOS').mkdir(parents=True, exist_ok=True)
(app / 'Contents/Resources').mkdir(parents=True, exist_ok=True)
shutil.copyfile(args.executable, app / 'Contents/MacOS/PersonalBoost')
(app / 'Contents/MacOS/PersonalBoost').chmod(0o755)
shutil.copyfile(root / 'LICENSE', app / 'Contents/Resources/LICENSE')
shutil.copyfile(root / 'LICENSE-FAQ.md', app / 'Contents/Resources/LICENSE-FAQ.md')
(app / 'Contents/Resources/service-catalog.json').write_text(json.dumps(catalog, indent=2) + '\n')
finder_only = {'invertSelectionInFinder', 'toggleHiddenFilesInFinder', 'newTextFileInFinder', 'newFolderInside', 'flattenFolder', 'combineContentsOfFolders', 'showSymlinkOriginal', 'openInTerminal'}
services = []
for action in catalog:
    text = action['id'] in {'openURLs', 'copyURLs'}
    record = {
        'NSMenuItem': {'default': 'PersonalBoost/' + action['title']},
        'NSMessage': 'perform', 'NSUserData': action['id'], 'NSPortName': 'PersonalBoost',
        'NSServiceDescription': action['title'] + ' using PersonalBoost.',
        'NSTimeout': '120000',
        'NSSendTypes': ['public.utf8-plain-text', 'public.file-url', 'NSFilenamesPboardType'] if text else ['public.file-url', 'NSFilenamesPboardType']
    }
    record['NSSendFileTypes'] = ['public.text'] if text else ['public.item']
    if action['id'] in finder_only:
        record['NSRequiredContext'] = {'NSApplicationIdentifier': 'com.apple.finder', 'NSServiceCategory': 'General'}
    services.append(record)
info = {
    'CFBundleIdentifier': 'local.allen.PersonalBoost', 'CFBundleName': 'PersonalBoost',
    'CFBundleDisplayName': 'PersonalBoost', 'CFBundleExecutable': 'PersonalBoost',
    'CFBundlePackageType': 'APPL', 'CFBundleShortVersionString': version, 'CFBundleVersion': version,
    'CFBundleInfoDictionaryVersion': '6.0', 'LSMinimumSystemVersion': '14.0',
    'LSUIElement': True, 'NSPrincipalClass': 'NSApplication',
    'NSHighResolutionCapable': True,
    'NSAppleEventsUsageDescription': 'PersonalBoost uses Finder Automation to create files and perform the Finder actions you request.',
    'NSDesktopFolderUsageDescription': 'PersonalBoost watches the screenshots folder you choose for new screenshots.',
    'NSDocumentsFolderUsageDescription': 'PersonalBoost accesses only the files and folders you choose for its file actions.',
    'NSDownloadsFolderUsageDescription': 'PersonalBoost accesses only the files and folders you choose for its file actions.',
    'NSServices': services,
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

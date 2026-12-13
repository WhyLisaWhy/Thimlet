#!/usr/bin/env python3
"""Prepare signed, architecture-specific feeds locally. Never pushes or publishes."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from urllib.parse import urlparse

from check_archive import check_archive

ROOT = Path(__file__).resolve().parents[1]


def prepare(archives, output, tools, account):
    version = (ROOT / 'VERSION').read_text().strip()
    config = json.loads((ROOT / 'updates/config.json').read_text())
    public = subprocess.check_output([str(tools / 'generate_keys'), '--account', account, '-p'], text=True).strip()
    if public != config['publicKey']:
        raise ValueError('Keychain signing key does not match the public key embedded in this app')
    output = output.absolute()
    if output.exists() or output.is_symlink():
        raise ValueError('Choose a new output directory; signed feeds are never overwritten')
    release_url = config['releasesURL'].rstrip('/') + '/download/v' + version + '/'
    if urlparse(release_url).scheme != 'https':
        raise ValueError('Release downloads require HTTPS')
    seen = set()
    validated = []
    for archive in archives:
        match = re.fullmatch(r'Thimlet-' + re.escape(version) + r'-(arm64|x86_64)\.zip', archive.name)
        if not match or match[1] in seen:
            raise ValueError('Supply one archive for each distinct supported architecture at VERSION')
        seen.add(match[1])
        validated.append((archive.resolve(), match[1]))
    if not validated or len(validated) > 2:
        raise ValueError('Supply one or two architecture archives')
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='.Thimlet-updates-', dir=output.parent) as folder:
        stage = Path(folder)
        feeds = stage / 'feeds'; feeds.mkdir()
        checked = []
        for archive, arch in validated:
            work = stage / arch; work.mkdir()
            shutil.copyfile(archive, work / archive.name)
            shutil.copyfile(archive.with_suffix('.zip.sha256'), work / (archive.name + '.sha256'))
            check_archive(work / archive.name, arch, release=True)
            checked.append((work, arch))
        for work, arch in checked:
            feed = feeds / f'appcast-{arch}.xml'
            subprocess.run([str(tools / 'generate_appcast'), '--account', account, '--maximum-deltas', '0',
                            '--download-url-prefix', release_url, '-o', str(feed), str(work)], check=True)
            subprocess.run([str(tools / 'sign_update'), '--account', account, '--verify', str(feed)], check=True)
        # An exclusive directory creation protects other prepared releases.
        output.mkdir()
        for feed in feeds.iterdir(): shutil.copyfile(feed, output / feed.name)
    print(f'Prepared signed feeds in {output}. No upload or repository changes were performed.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--tools', type=Path, required=True, help='Sparkle bin directory from locate_sparkle.py --tools')
    parser.add_argument('--account', default='PersonalBoost', help='Keychain account used for the existing update signing key')
    parser.add_argument('archives', type=Path, nargs='+')
    args = parser.parse_args()
    prepare(args.archives, args.output, args.tools, args.account)

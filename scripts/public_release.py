#!/usr/bin/env python3
"""Preflight both public ZIPs. Upload only when explicitly requested."""
import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile

from check_archive import check_archive

ROOT = Path(__file__).resolve().parents[1]


def release(directory, notes=None):
    version = (ROOT / 'VERSION').read_text().strip()
    with tempfile.TemporaryDirectory(prefix='Thimlet-public-') as folder:
        assets = []
        for arch in ('arm64', 'x86_64'):
            name = f'Thimlet-{version}-{arch}.zip'
            archive = Path(folder) / name
            for filename in (name, name + '.sha256'):
                copy = Path(folder) / filename
                shutil.copyfile(directory / filename, copy)
                assets.append(copy)
            check_archive(archive, arch, release=True)
        if notes is None:
            print('Both release archives verified. No upload requested.')
            return
        # Require an existing tag on the exact checked-out commit.
        tag = 'v' + version
        head = subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
        refs = subprocess.check_output(['git', 'ls-remote', 'https://github.com/WhyLisaWhy/Thimlet.git',
                                        'refs/tags/' + tag, 'refs/tags/' + tag + '^{}'], text=True)
        if head not in {line.split()[0] for line in refs.splitlines()}:
            raise ValueError('The remote release tag must point at the checked-out commit')
        subprocess.run(['gh', 'release', 'create', tag, '--verify-tag', '--repo', 'WhyLisaWhy/Thimlet',
                        '--title', f'Thimlet {version} Preview', '--notes-file', notes, *assets], check=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--publish-with-notes', type=Path, metavar='FILE')
    args = parser.parse_args()
    release(args.directory, args.publish_with_notes)

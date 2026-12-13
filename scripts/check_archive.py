#!/usr/bin/env python3
"""Check the checksum and extracted app without installing or launching its UI."""
import argparse
import hashlib
from pathlib import Path, PurePosixPath
import platform
import stat
import subprocess
import sys
import tempfile
import zipfile
from bundle_paths import validate_members


def check_archive(archive, arch, *, release=False):
    archive = Path(archive).resolve()
    expected = hashlib.sha256(archive.read_bytes()).hexdigest() + '  ' + archive.name + '\n'
    if archive.with_suffix('.zip.sha256').read_text() != expected:
        raise ValueError('Checksum does not match the archive')
    with zipfile.ZipFile(archive) as zipped:
        if zipped.testzip() is not None:
            raise ValueError('Archive CRC check failed')
        members = {}
        for item in zipped.infolist():
            if item.filename in members:
                raise ValueError('Unsafe or duplicate archive entry')
            kind = stat.S_IFMT(item.external_attr >> 16)
            members[item.filename] = (kind, zipped.read(item).decode('utf-8') if kind == stat.S_IFLNK else None)
        validate_members(members, 'Thimlet.app')
    with tempfile.TemporaryDirectory(prefix='Thimlet-verify-') as folder:
        subprocess.run(['ditto', '-x', '-k', str(archive), folder], check=True)
        if release:
            from release_identity import verify_release_identity
            verify_release_identity(Path(folder) / 'Thimlet.app')
        command = [sys.executable, str(Path(__file__).resolve().parents[1] / 'Tests/check_bundle.py'),
                   str(Path(folder) / 'Thimlet.app'), '--arch', arch]
        if platform.machine() != arch:
            command.append('--structural')
        subprocess.run(command, check=True)
    print(f'PASS: archive extraction and SHA-256: {archive.name}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('archive', type=Path)
    parser.add_argument('--arch', required=True, choices=['arm64', 'x86_64'])
    parser.add_argument('--release', action='store_true', help='Require the pinned public release identity')
    args = parser.parse_args()
    check_archive(args.archive, args.arch, release=args.release)

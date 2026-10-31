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


def check_archive(archive, arch):
    archive = Path(archive).resolve()
    expected = hashlib.sha256(archive.read_bytes()).hexdigest() + '  ' + archive.name + '\n'
    if archive.with_suffix('.zip.sha256').read_text() != expected:
        raise ValueError('Checksum does not match the archive')
    with zipfile.ZipFile(archive) as zipped:
        if zipped.testzip() is not None:
            raise ValueError('Archive CRC check failed')
        names = set()
        for item in zipped.infolist():
            path = PurePosixPath(item.filename)
            if (path.is_absolute() or '..' in path.parts or not path.parts or
                    path.parts[0] != 'PersonalBoost.app' or item.filename in names or
                    stat.S_IFMT(item.external_attr >> 16) not in {stat.S_IFREG, stat.S_IFDIR}):
                raise ValueError('Unsafe or duplicate archive entry')
            names.add(item.filename)
    with tempfile.TemporaryDirectory(prefix='PersonalBoost-verify-') as folder:
        subprocess.run(['ditto', '-x', '-k', str(archive), folder], check=True)
        command = [sys.executable, str(Path(__file__).resolve().parents[1] / 'Tests/check_bundle.py'),
                   str(Path(folder) / 'PersonalBoost.app'), '--arch', arch]
        if platform.machine() != arch:
            command.append('--structural')
        subprocess.run(command, check=True)
    print(f'PASS: archive extraction and SHA-256: {archive.name}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('archive', type=Path)
    parser.add_argument('--arch', required=True, choices=['arm64', 'x86_64'])
    args = parser.parse_args()
    check_archive(args.archive, args.arch)

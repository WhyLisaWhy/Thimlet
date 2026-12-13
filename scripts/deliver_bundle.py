#!/usr/bin/env python3
"""Publish a bundle to a new path. Never replace an app, archive, or checksum."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import stat
import subprocess
import tempfile
import zipfile
from bundle_paths import validate_members


def deliver(source, destination):
    source = source.resolve()
    # Do not resolve the final component: an existing symlink is a collision too.
    destination = destination.absolute()
    sidecar = destination.with_suffix(destination.suffix + '.sha256')
    if os.path.lexists(destination) or (destination.suffix == '.zip' and os.path.lexists(sidecar)):
        raise ValueError('Refusing to replace an existing output or checksum; choose a new path')
    if destination.suffix not in {'.zip', '.app'}:
        raise ValueError('Output must end in .zip or .app')
    members = sorted(source.rglob('*'))
    validate_members({str(Path(source.name) / p.relative_to(source)): (stat.S_IFMT(p.lstat().st_mode), os.readlink(p) if p.is_symlink() else None) for p in members}, source.name)
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.suffix == '.app':
        shutil.copytree(source, destination, copy_function=shutil.copyfile, symlinks=True)
        for path in members:
            if not path.is_symlink():
                (destination / path.relative_to(source)).chmod(path.stat().st_mode & 0o777)
        subprocess.run(['codesign', '--verify', '--deep', '--strict', str(destination)], check=True)
    else:
        with tempfile.TemporaryDirectory(prefix='.Thimlet-delivery-', dir=destination.parent) as folder:
            staged = Path(folder) / 'app.zip'
            with zipfile.ZipFile(staged, 'x', zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
                for path in members:
                    if path.is_file() or path.is_symlink():
                        entry = zipfile.ZipInfo(str(Path(source.name) / path.relative_to(source)))
                        entry.create_system = 3
                        entry.external_attr = path.lstat().st_mode << 16
                        entry.compress_type = zipfile.ZIP_DEFLATED
                        archive.writestr(entry, os.readlink(path).encode('utf-8') if path.is_symlink() else path.read_bytes(), compresslevel=9)
            digest = hashlib.sha256(staged.read_bytes()).hexdigest()
            staged_checksum = Path(folder) / 'checksum'
            staged_checksum.write_text(f'{digest}  {destination.name}\n')
            # Exclusive hard links publish each staged file without an overwrite race.
            os.link(staged_checksum, sidecar)
            try:
                os.link(staged, destination)
            except BaseException:
                sidecar.unlink()
                raise
    print(f'Created {destination}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--app', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    deliver(args.app, args.output)

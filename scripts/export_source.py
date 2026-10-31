#!/usr/bin/env python3
"""Export only explicitly reviewed release files into a new directory."""
import argparse
from pathlib import Path, PurePosixPath
import shutil


def export_source(source, output):
    source = Path(source).resolve()
    output = Path(output).absolute()
    manifest = source / 'scripts/release-files.txt'
    if manifest.is_symlink() or manifest.parent.is_symlink():
        raise ValueError('Export manifest must not be a symbolic link')
    names = [line.strip() for line in manifest.read_text().splitlines() if line.strip() and not line.startswith('#')]
    if len(names) != len(set(names)):
        raise ValueError('Duplicate export paths')
    paths = []
    for name in names:
        relative = PurePosixPath(name)
        if relative.is_absolute() or '..' in relative.parts or str(relative) != name:
            raise ValueError(f'Invalid export path: {name}')
        path = source.joinpath(*relative.parts)
        cursor = source
        for part in relative.parts:
            cursor = cursor / part
            if cursor.is_symlink():
                raise ValueError(f'Symbolic links are not exportable: {name}')
        if not path.is_file():
            raise ValueError(f'Export requires a regular file: {name}')
        paths.append((path, relative))
    output.mkdir(parents=True, exist_ok=False)
    for path, relative in paths:
        destination = output.joinpath(*relative.parts)
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, destination)
        destination.chmod(path.stat().st_mode & 0o777)
    print(f'Exported {len(paths)} allowlisted files')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--source', type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    export_source(args.source, args.output)

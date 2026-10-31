#!/usr/bin/env python3
import importlib.util
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('export_source', ROOT / 'scripts/export_source.py')
exporter = importlib.util.module_from_spec(spec)
spec.loader.exec_module(exporter)

class ExportChecks(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='PersonalBoost-export-test-')
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.source = self.root / 'source'
        self.output = self.root / 'export'
        self.manifest = self.source / 'scripts/release-files.txt'
        self.manifest.parent.mkdir(parents=True)
        self.names = ['README.md', 'Sources/App/main.swift', 'scripts/release-files.txt']
        self.manifest.write_text('\n'.join(self.names) + '\n')
        for name in self.names[:-1]:
            path = self.source / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('reviewed source\n')

    def test_excludes_private_notes_credentials_caches_and_extra_source(self):
        excluded = ['docs/design.md', 'docs/progress.md', 'docs/superpowers/private.md',
                    '.git/config', '.env', '.aws/credentials', '.agents/memory',
                    '.superpowers/ledger', '.cache/file', '.build/output',
                    'Sources/App/private-notes.swift', 'dist/old.zip']
        for name in excluded:
            path = self.source / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('private sentinel')
        exporter.export_source(self.source, self.output)
        self.assertEqual(sorted(str(p.relative_to(self.output)) for p in self.output.rglob('*') if p.is_file()), sorted(self.names))
        self.assertFalse(any(b'private sentinel' in p.read_bytes() for p in self.output.rglob('*') if p.is_file()))

    def test_rejects_symlink_file(self):
        outside = self.root / 'private.txt'
        outside.write_text('private sentinel')
        link = self.source / 'README.md'
        link.unlink()
        link.symlink_to(outside)
        with self.assertRaises(ValueError):
            exporter.export_source(self.source, self.output)
        self.assertFalse(self.output.exists())

    def test_rejects_symlink_parent(self):
        outside = self.root / 'private-folder'
        outside.mkdir()
        (outside / 'private.txt').write_text('private sentinel')
        (self.source / 'link').symlink_to(outside, target_is_directory=True)
        self.manifest.write_text('link/private.txt\n')
        with self.assertRaises(ValueError):
            exporter.export_source(self.source, self.output)
        self.assertFalse(self.output.exists())

    def test_rejects_traversal_and_existing_output(self):
        self.manifest.write_text('../private.txt\n')
        with self.assertRaises(ValueError):
            exporter.export_source(self.source, self.output)
        self.manifest.write_text('README.md\n')
        self.output.mkdir()
        keep = self.output / 'keep'
        keep.write_text('keep')
        with self.assertRaises(FileExistsError):
            exporter.export_source(self.source, self.output)
        self.assertEqual(keep.read_text(), 'keep')

if __name__ == '__main__':
    unittest.main()

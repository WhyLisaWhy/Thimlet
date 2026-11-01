#!/usr/bin/env python3
"""Exercise generated bundles and deliverables with disposable filesystem fixtures."""
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import stat
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]

class PackagingChecks(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix='PersonalBoost-packaging-')
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.app = self.root / 'PersonalBoost.app'
        binary = self.root / 'fixture-executable'
        catalog = [dict(id=i, title=t) for i, t in re.findall(r'case \.(\w+): return "([^"]+)"', (ROOT / 'Sources/PersonalBoostCore/ServiceCatalog.swift').read_text())]
        self.assertEqual(len(catalog), 36)
        binary.write_text('#!/usr/bin/env python3\nprint(' + repr(json.dumps(catalog)) + ')\n')
        binary.chmod(0o755)
        self.run_script('make_bundle.py', '--executable', binary, '--output', self.app)

    def run_script(self, script, *args, success=True):
        result = subprocess.run([sys.executable, str(ROOT / 'scripts' / script), *map(str, args)], capture_output=True, text=True)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def test_bundle_version_and_license(self):
        info = plistlib.loads((self.app / 'Contents/Info.plist').read_bytes())
        self.assertEqual(info['CFBundleShortVersionString'], (ROOT / 'VERSION').read_text().strip())
        self.assertEqual(info['CFBundleVersion'], (ROOT / 'BUILD_NUMBER').read_text().strip())
        self.assertEqual((self.app / 'Contents/Resources/LICENSE').read_bytes(), (ROOT / 'LICENSE').read_bytes())
        self.assertEqual(len(info['NSServices']), 36)

    def test_archive_modes_and_checksum(self):
        target = self.root / 'release.zip'
        self.run_script('deliver_bundle.py', '--app', self.app, '--output', target)
        with zipfile.ZipFile(target) as archive:
            self.assertIsNone(archive.testzip())
            entry = archive.getinfo('PersonalBoost.app/Contents/MacOS/PersonalBoost')
            self.assertTrue((entry.external_attr >> 16) & stat.S_IXUSR)
        checksum = target.with_suffix('.zip.sha256').read_text()
        self.assertEqual(checksum, hashlib.sha256(target.read_bytes()).hexdigest() + '  release.zip\n')
        result = subprocess.run(['shasum', '-a', '256', '-c', 'release.zip.sha256'], cwd=self.root, capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        with target.open('ab') as output:
            output.write(b'corruption')
        result = subprocess.run(['shasum', '-a', '256', '-c', 'release.zip.sha256'], cwd=self.root, capture_output=True)
        self.assertNotEqual(result.returncode, 0)

    def test_project_notice_is_bundled_with_the_license(self):
        notice = self.app / 'Contents/Resources/NOTICE'
        self.assertTrue(notice.is_file(), 'The app must carry its project copyright and license grant')
        self.assertEqual(notice.read_bytes(), (ROOT / 'NOTICE').read_bytes())

    def test_framework_links_survive_archive_and_extraction(self):
        framework = self.app / 'Contents/Frameworks/Sparkle.framework'
        (framework / 'Versions/B').mkdir(parents=True)
        (framework / 'Versions/B/Sparkle').write_bytes(b'framework fixture')
        (framework / 'Versions/Current').symlink_to('B')
        (framework / 'Sparkle').symlink_to('Versions/Current/Sparkle')
        target = self.root / 'framework.zip'
        self.run_script('deliver_bundle.py', '--app', self.app, '--output', target)
        unpacked = self.root / 'unpacked'
        subprocess.run(['ditto', '-x', '-k', str(target), str(unpacked)], check=True)
        copied = unpacked / 'PersonalBoost.app/Contents/Frameworks/Sparkle.framework'
        self.assertTrue((copied / 'Sparkle').is_symlink())
        self.assertEqual((copied / 'Sparkle').read_bytes(), b'framework fixture')

    def test_refuses_framework_link_escaping_bundle(self):
        framework = self.app / 'Contents/Frameworks/Sparkle.framework'
        framework.mkdir(parents=True)
        (framework / 'escape').symlink_to('/etc/passwd')
        target = self.root / 'unsafe.zip'
        self.run_script('deliver_bundle.py', '--app', self.app, '--output', target, success=False)
        self.assertFalse(target.exists())

    def test_updates_require_signatures_and_default_to_manual(self):
        info = plistlib.loads((self.app / 'Contents/Info.plist').read_bytes())
        self.assertTrue(info.get('SUVerifyUpdateBeforeExtraction'), 'Update archives must be verified before extraction')
        self.assertTrue(info.get('SURequireSignedFeed'), 'Update feed must be signed')
        self.assertIs(info.get('SUEnableAutomaticChecks'), False)
        self.assertIs(info.get('SUAllowsAutomaticUpdates'), False)
        self.assertIs(info.get('SUEnableSystemProfiling'), False)

    def test_refuses_existing_zip_and_checksum(self):
        target = self.root / 'release.zip'
        target.write_bytes(b'preserve')
        self.run_script('deliver_bundle.py', '--app', self.app, '--output', target, success=False)
        self.assertEqual(target.read_bytes(), b'preserve')
        target.unlink()
        sidecar = target.with_suffix('.zip.sha256')
        sidecar.write_text('preserve sidecar')
        self.run_script('deliver_bundle.py', '--app', self.app, '--output', target, success=False)
        self.assertFalse(target.exists())
        self.assertEqual(sidecar.read_text(), 'preserve sidecar')

    def test_hardened_signature_allows_finder_automation(self):
        # A real Mach-O/signature checks the entitlement embedded by the same
        # signer as release builds, without requiring a Developer ID identity.
        binary = self.app / 'Contents/MacOS/PersonalBoost'
        shutil.copyfile('/usr/bin/true', binary)
        binary.chmod(0o755)
        self.run_script('sign_bundle.py', self.app, '--hardened-runtime')
        result = subprocess.run(['codesign', '-d', '--entitlements', ':-', str(self.app)], capture_output=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue(result.stdout, 'Hardened runtime signature has no Apple Events entitlement')
        self.assertEqual(plistlib.loads(result.stdout), {'com.apple.security.automation.apple-events': True})

    def test_refuses_existing_app(self):
        target = self.root / 'installed.app'
        target.mkdir()
        marker = target / 'keep'
        marker.write_text('installed')
        self.run_script('deliver_bundle.py', '--app', self.app, '--output', target, success=False)
        self.assertEqual(marker.read_text(), 'installed')

if __name__ == '__main__':
    unittest.main()

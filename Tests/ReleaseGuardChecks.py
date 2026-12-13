#!/usr/bin/env python3
"""Verify private publication guards stop before any GitHub mutation."""
import json
import importlib.util
from unittest.mock import patch
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class ReleaseGuardChecks(unittest.TestCase):
    def test_public_build_rejects_adhoc_and_other_signers(self):
        with tempfile.TemporaryDirectory() as temp:
            for identity in ['-', 'Other Identity']:
                env = dict(os.environ, THIMLET_RELEASE='1', SIGN_IDENTITY=identity)
                env.pop('NOTARY_PROFILE', None)
                output = Path(temp) / 'blocked.zip'
                result = subprocess.run(['bash', ROOT / 'scripts/build.sh', output],
                                        capture_output=True, text=True, env=env)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('pinned Thimlet signing identity', result.stderr)
                self.assertFalse(output.exists())

    def test_adhoc_bundle_denied_by_feed_policy(self):
        sys.path.insert(0, str(ROOT / 'scripts'))
        self.addCleanup(lambda: sys.path.remove(str(ROOT / 'scripts')))
        from release_identity import verify_release_identity
        with tempfile.TemporaryDirectory() as temp:
            binary = Path(temp) / 'fixture'
            import shutil
            shutil.copy('/usr/bin/true', binary)
            subprocess.run(['codesign', '--force', '--sign', '-', '--identifier',
                            'local.allen.PersonalBoost', binary], check=True)
            with self.assertRaises(subprocess.CalledProcessError):
                verify_release_identity(binary)

    def test_failed_second_archive_stops_upload_and_feed_generation(self):
        sys.path.insert(0, str(ROOT / 'scripts'))
        self.addCleanup(lambda: sys.path.remove(str(ROOT / 'scripts')))
        import public_release
        import prepare_updates
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            version = (ROOT / 'VERSION').read_text().strip()
            files = [folder / f'Thimlet-{version}-{arch}.zip' for arch in ('arm64', 'x86_64')]
            for archive in files:
                archive.touch()
                archive.with_suffix('.zip.sha256').touch()
            def check(candidate, arch, *, release):
                self.assertTrue(release)
                self.assertNotIn(candidate, files)
                if arch == 'x86_64':
                    raise ValueError('certificate mismatch')
            public = json.loads((ROOT / 'updates/config.json').read_text())['publicKey']
            with patch.object(public_release, 'check_archive', side_effect=check), \
                 patch.object(prepare_updates, 'check_archive', side_effect=check), \
                 patch.object(subprocess, 'check_output', return_value=public), \
                 patch.object(subprocess, 'run') as command:
                with self.assertRaisesRegex(ValueError, 'certificate mismatch'):
                    public_release.release(folder, folder / 'notes')
                with self.assertRaisesRegex(ValueError, 'certificate mismatch'):
                    prepare_updates.prepare(files, folder / 'feeds', folder, 'fixture')
                command.assert_not_called()
                self.assertFalse((folder / 'feeds').exists())

    def test_draft_lookup_before_github_creates_the_tag(self):
        sys.path.insert(0, str(ROOT / 'scripts'))
        self.addCleanup(lambda: sys.path.remove(str(ROOT / 'scripts')))
        spec = importlib.util.spec_from_file_location('private_prerelease', ROOT / 'scripts/private_prerelease.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        draft = dict(id=123, tag_name='v1.1.0', draft=True, assets=[])
        def api(endpoint):
            if '/releases/tags/' in endpoint:
                raise subprocess.CalledProcessError(1, ['gh', 'api', endpoint], stderr='HTTP 404: tag not yet created')
            if endpoint.startswith('repos/owner/project/releases?'):
                return [draft]
            raise AssertionError(endpoint)
        with patch.object(module, 'gh_json', side_effect=api):
            self.assertEqual(module.get_draft_release('owner/project', 'v1.1.0')['id'], 123)


    def test_public_wrong_identity_and_stale_commit_are_rejected(self):
        for private, identity, commit in [(False, 42, 'a' * 40), (True, 99, 'a' * 40), (True, 42, 'b' * 40)]:
            with self.subTest(private=private, identity=identity, commit=commit), tempfile.TemporaryDirectory() as folder:
                folder = Path(folder)
                log = folder / 'calls.jsonl'
                metadata = dict(private=private, id=identity, full_name='owner/project', default_branch='main', archived=False)
                stub = folder / 'gh'
                stub.write_text('#!' + sys.executable + '\nimport json,sys\nfrom pathlib import Path\n'
                                + 'args=sys.argv[1:]\nwith Path(' + repr(str(log)) + ').open("a") as f: f.write(json.dumps(args)+"\\n")\n'
                                + 'print(json.dumps(' + repr(metadata) + ' if args[-1]=="repos/owner/project" else {"sha":"' + 'a' * 40 + '"}))\n')
                stub.chmod(0o755)
                git = folder / 'git'
                git.write_text('#!' + sys.executable + '\nimport sys\nprint("' + 'a' * 40 + '" if "rev-parse" in sys.argv else "")\n')
                git.chmod(0o755)
                env = dict(os.environ, PATH=str(folder) + os.pathsep + os.environ['PATH'])
                result = subprocess.run([sys.executable, str(ROOT / 'scripts/private_prerelease.py'),
                                         '--repo', 'owner/project', '--expected-repo-id', '42', '--commit', commit,
                                         str(folder / 'never-read.zip')], env=env, capture_output=True, text=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertTrue('identity/visibility' in result.stderr or 'exact remote' in result.stderr, result.stderr)
                calls = [json.loads(line) for line in log.read_text().splitlines()]
                self.assertTrue(all(args[0] == 'api' and len(args) == 2 for args in calls), calls)

if __name__ == '__main__':
    unittest.main()

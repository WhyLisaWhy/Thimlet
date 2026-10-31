#!/usr/bin/env python3
"""Verify private publication guards stop before any GitHub mutation."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]

class ReleaseGuardChecks(unittest.TestCase):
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

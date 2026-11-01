#!/usr/bin/env python3
"""Real Sparkle downloads, signature rejection, cancellation and replacement in disposable apps."""
import argparse
import functools
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import threading
import time
import uuid

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument('--framework', type=Path, required=True)
parser.add_argument('--executable', type=Path, required=True)
args = parser.parse_args()
tools = args.framework.parents[2] / 'bin'

class QuietHandler(SimpleHTTPRequestHandler):
    def log_message(self, *args): pass

def run(*command, **kwargs):
    result = subprocess.run(list(map(str, command)), capture_output=True, text=True, **kwargs)
    if result.returncode:
        raise AssertionError(result.stdout + result.stderr)
    return result.stdout

with tempfile.TemporaryDirectory(prefix='Thimlet-update-fixtures-') as temporary:
    root = Path(temporary)
    # A test executable needs its framework before it can generate a disposable key.
    base = root / 'base/ThimletFixture.app'
    (base / 'Contents/MacOS').mkdir(parents=True)
    shutil.copy2(args.executable, base / 'Contents/MacOS/Fixture')
    shutil.copytree(args.framework, base / 'Contents/Frameworks/Sparkle.framework', symlinks=True)
    run(base / 'Contents/MacOS/Fixture', '--make-test-key', root / 'key', root / 'public-key')
    key = (root / 'public-key').read_text()
    for mode in ['tampered-feed', 'tampered-archive', 'cancel', 'install']:
        case = root / mode
        case.mkdir()
        web = case / 'web'; web.mkdir()
        server = ThreadingHTTPServer(('127.0.0.1', 0), functools.partial(QuietHandler, directory=web))
        worker = threading.Thread(target=server.serve_forever, daemon=True); worker.start()
        port = server.server_address[1]
        identifier = 'org.thimlet.update-fixture.' + uuid.uuid4().hex
        host = case / 'installed/ThimletFixture.app'
        update = case / 'new/ThimletFixture.app'
        result = case / 'result.txt'
        info = dict(CFBundleIdentifier=identifier, CFBundleName='ThimletFixture', CFBundleExecutable='Fixture', CFBundlePackageType='APPL',
                    LSMinimumSystemVersion='14.0', LSUIElement=True, SUFeedURL=f'http://127.0.0.1:{port}/appcast.xml',
                    SUPublicEDKey=key, SUEnableAutomaticChecks=False, SUEnableSystemProfiling=False,
                    SUVerifyUpdateBeforeExtraction=True, SURequireSignedFeed=True, SUSignedFeedFailureExpirationInterval=0,
                    SUAllowsAutomaticUpdates=False, SUShowReleaseNotes=False,
                    NSAppTransportSecurity={'NSAllowsLocalNetworking':True}, FixtureResult=str(result), FixtureMode=mode)
        for app, version in [(host, '1.0.0'), (update, '2.0.0')]:
            shutil.copytree(base, app, symlinks=True)
            (app / 'Contents/Info.plist').write_bytes(plistlib.dumps(dict(info, CFBundleVersion=version, CFBundleShortVersionString=version)))
            # This identity is unique to a disposable fixture; production uses sign_bundle.py.
            run('codesign', '--force', '--deep', '--sign', '-', app)
        archive = web / 'update.zip'
        run('ditto', '-c', '-k', '--keepParent', update, archive)
        run(tools / 'generate_appcast', '--ed-key-file', root / 'key', '--maximum-deltas', '0', '--download-url-prefix', f'http://127.0.0.1:{port}/', web)
        if mode == 'tampered-feed':
            feed = web / 'appcast.xml'
            feed.write_bytes(feed.read_bytes().replace(b'ThimletFixture', b'ForgedFixture'))
        elif mode == 'tampered-archive':
            data = bytearray(archive.read_bytes()); data[len(data)//2] ^= 1; archive.write_bytes(data)
        process = None
        try:
            process = subprocess.Popen([str(host / 'Contents/MacOS/Fixture')], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            deadline = time.monotonic() + 55
            while not result.exists() and time.monotonic() < deadline:
                time.sleep(0.1)
            assert result.exists(), f'{mode}: no completion result'
            outcome = result.read_text()
            if mode.startswith('tampered'):
                assert outcome.startswith('rejected:'), f'{mode}: {outcome}'
                assert plistlib.loads((host / 'Contents/Info.plist').read_bytes())['CFBundleVersion'] == '1.0.0'
            elif mode == 'cancel':
                assert outcome == 'cancelled', outcome
                assert plistlib.loads((host / 'Contents/Info.plist').read_bytes())['CFBundleVersion'] == '1.0.0'
            else:
                assert outcome == 'installed and relaunched 2.0.0', outcome
                assert plistlib.loads((host / 'Contents/Info.plist').read_bytes())['CFBundleVersion'] == '2.0.0'
                run('codesign', '--verify', '--deep', '--strict', host)
            print(f'PASS: actual Sparkle {mode}: {outcome}', flush=True)
        finally:
            if process and process.poll() is None:
                process.terminate()
                process.wait(timeout=5)
            server.shutdown(); server.server_close(); worker.join(timeout=5)
            # Only this test's unique preferences/cache namespace is removed.
            subprocess.run(['defaults', 'delete', identifier], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            cache = Path.home() / 'Library/Caches' / identifier
            if cache.exists(): shutil.rmtree(cache)
print('ALL DISPOSABLE UPDATE INTEGRATION CHECKS PASSED')

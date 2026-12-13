#!/usr/bin/env python3
"""Sign generated bundles; runtime mode can also be exercised with ad-hoc fixtures."""
import argparse
from pathlib import Path
import subprocess
import re


def sign_bundle(app, identity='-', hardened_runtime=False, self_signed=None):
    if self_signed:
        if identity != '-' or hardened_runtime or not re.fullmatch(r'[0-9a-fA-F]{40}', self_signed):
            raise ValueError('Self-signing requires a certificate fingerprint and no Developer ID options')
        identity = self_signed
    developer_id = identity != '-' and not self_signed
    signer = ['codesign', '--force', '--sign', identity]
    if self_signed:
        signer.append('--timestamp=none')
    framework = Path(app) / 'Contents/Frameworks/Sparkle.framework'
    if framework.exists():
        nested = framework / 'Versions/B'
        # Sign inside out, preserving each helper's own bundle identifier.
        for path in [nested / 'Autoupdate', nested / 'Updater.app',
                     nested / 'XPCServices/Downloader.xpc', nested / 'XPCServices/Installer.xpc', framework]:
            command = signer.copy()
            if developer_id:
                command += ['--options', 'runtime', '--timestamp']
            subprocess.run([*command, str(path)], check=True)
    command = [*signer, '--identifier', 'local.allen.PersonalBoost']
    if hardened_runtime or developer_id:
        command += ['--options', 'runtime', '--entitlements', str(Path(__file__).with_name('Thimlet.entitlements'))]
    if developer_id:
        command.append('--timestamp')
    subprocess.run([*command, str(app)], check=True)
    if self_signed:
        # Refuse a per-build cdhash requirement or an unexpected signing identity.
        expected = f'identifier "local.allen.PersonalBoost" and certificate leaf = H"{self_signed.lower()}"'
        details = subprocess.check_output(['codesign', '-d', '-r-', str(app)], text=True, stderr=subprocess.STDOUT)
        if 'designated => ' + expected not in details.splitlines():
            raise ValueError('Unexpected designated requirement: ' + details)
        subprocess.run(['codesign', '--verify', '--strict', '--deep', '-R', '=' + expected, str(app)], check=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('app', type=Path)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--identity', default='-')
    mode.add_argument('--self-signed', metavar='FINGERPRINT')
    parser.add_argument('--hardened-runtime', action='store_true')
    args = parser.parse_args()
    sign_bundle(args.app, args.identity, args.hardened_runtime, args.self_signed)

#!/usr/bin/env python3
"""Sign generated bundles; runtime mode can also be exercised with ad-hoc fixtures."""
import argparse
from pathlib import Path
import subprocess


def sign_bundle(app, identity='-', hardened_runtime=False):
    framework = Path(app) / 'Contents/Frameworks/Sparkle.framework'
    if framework.exists():
        nested = framework / 'Versions/B'
        # Sign inside out, preserving each helper's own bundle identifier.
        for path in [nested / 'Autoupdate', nested / 'Updater.app',
                     nested / 'XPCServices/Downloader.xpc', nested / 'XPCServices/Installer.xpc', framework]:
            command = ['codesign', '--force', '--sign', identity]
            if identity != '-':
                command += ['--options', 'runtime', '--timestamp']
            subprocess.run([*command, str(path)], check=True)
    command = ['codesign', '--force', '--sign', identity, '--identifier', 'local.allen.PersonalBoost']
    if hardened_runtime or identity != '-':
        command += ['--options', 'runtime', '--entitlements', str(Path(__file__).with_name('PersonalBoost.entitlements'))]
    if identity != '-':
        command.append('--timestamp')
    subprocess.run([*command, str(app)], check=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('app', type=Path)
    parser.add_argument('--identity', default='-')
    parser.add_argument('--hardened-runtime', action='store_true')
    args = parser.parse_args()
    sign_bundle(args.app, args.identity, args.hardened_runtime)

"""Compare two extracted Thimlet releases without installing either app."""
import argparse
from pathlib import Path
import plistlib
import re
import subprocess


def inspect(app):
    info = plistlib.loads((app / 'Contents/Info.plist').read_bytes())
    if info['CFBundleIdentifier'] != 'local.allen.PersonalBoost':
        raise ValueError('Unexpected bundle identifier')
    subprocess.run(['codesign', '--verify', '--deep', '--strict', app], check=True)
    details = subprocess.check_output(['codesign', '-d', '-r-', '--verbose=4', app],
                                      stderr=subprocess.STDOUT, text=True)
    requirement = re.search(r'^designated => (.+)$', details, re.M)
    digest = re.search(r'^CDHash=(\w+)$', details, re.M)
    if not requirement or not digest:
        raise ValueError('Missing designated requirement or code hash')
    return int(info['CFBundleVersion']), digest[1], requirement[1]


def check(previous, candidate, fingerprint):
    if not re.fullmatch('[a-fA-F0-9]{40}', fingerprint):
        raise ValueError('Expected a certificate fingerprint')
    expected = f'identifier "local.allen.PersonalBoost" and certificate leaf = H"{fingerprint.lower()}"'
    old, new = inspect(previous), inspect(candidate)
    if old[0] >= new[0] or old[1] == new[1]:
        raise ValueError('Supply different builds in increasing build order')
    if old[2] != expected or new[2] != expected:
        raise ValueError('Signing identity differs from the pinned certificate')
    for app, requirement in [(candidate, old[2]), (previous, new[2])]:
        subprocess.run(['codesign', '--verify', '-R', '=' + requirement, app], check=True)
    print(f'PASS: builds {old[0]} and {new[0]} have different hashes and satisfy each other’s signing requirements')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('previous', type=Path)
    parser.add_argument('candidate', type=Path)
    parser.add_argument('fingerprint')
    args = parser.parse_args()
    check(args.previous, args.candidate, args.fingerprint)

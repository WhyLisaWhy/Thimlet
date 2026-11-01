#!/usr/bin/env python3
"""Deliberate private-only prerelease creation. Never changes repository visibility."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile
from check_archive import check_archive


def gh_json(endpoint):
    return json.loads(subprocess.check_output(['gh', 'api', endpoint], text=True))


def matching_releases(repo, tag):
    matches = []
    page = 1
    while True:
        releases = gh_json(f'repos/{repo}/releases?per_page=100&page={page}')
        matches.extend(release for release in releases if release['tag_name'] == tag)
        if len(releases) < 100:
            return matches
        page += 1


def get_draft_release(repo, tag):
    # GitHub creates the tag only when publishing; /releases/tags/TAG returns
    # 404 for a new draft even after all its assets have uploaded successfully.
    matches = matching_releases(repo, tag)
    if len(matches) != 1 or matches[0]['draft'] is not True:
        raise SystemExit('Expected exactly one unpublished draft for this tag')
    return matches[0]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--repo', required=True)
    parser.add_argument('--expected-repo-id', required=True, type=int)
    parser.add_argument('--commit', required=True)
    parser.add_argument('archives', nargs='+', type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r'[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+', args.repo):
        raise SystemExit('Expected OWNER/REPO')
    if not re.fullmatch(r'[0-9a-f]{40}', args.commit):
        raise SystemExit('Expected a full commit SHA')
    root = Path(__file__).resolve().parents[1]
    version = (root / 'VERSION').read_text().strip()
    tag = 'v' + version
    repo = gh_json(f'repos/{args.repo}')
    if (repo['full_name'] != args.repo or repo['id'] != args.expected_repo_id or
            repo['private'] is not True or repo.get('archived')):
        raise SystemExit('Repository identity/visibility differs from the explicit private target')
    head = subprocess.check_output(['git', '-C', str(root), 'rev-parse', 'HEAD'], text=True).strip()
    dirty = subprocess.check_output(['git', '-C', str(root), 'status', '--porcelain'], text=True).strip()
    remote_head = gh_json(f'repos/{args.repo}/commits/{repo["default_branch"]}')['sha']
    if dirty or head != args.commit or remote_head != args.commit:
        raise SystemExit('Use a clean checkout at the exact remote default-branch commit')
    tags = gh_json(f'repos/{args.repo}/git/matching-refs/tags/{tag}')
    if any(t['ref'] == f'refs/tags/{tag}' for t in tags):
        raise SystemExit('Tag already exists; refusing to replace or reuse a release')
    if matching_releases(args.repo, tag):
        raise SystemExit('Release or draft already exists; refusing to create a duplicate')
    if len(args.archives) not in {1, 2}:
        raise SystemExit('Supply one verified archive per available CPU architecture')
    assets = []
    seen = set()
    for archive in args.archives:
        match = re.fullmatch(r'Thimlet-' + re.escape(version) + r'-(arm64|x86_64)\.zip', archive.name)
        if not match or match[1] in seen:
            raise SystemExit('Unexpected or duplicate versioned archive name')
        arch = match[1]
        seen.add(arch)
        check_archive(archive, arch)
        # Initial release helper must not accidentally label a Developer ID build ad-hoc.
        import zipfile
        with zipfile.ZipFile(archive) as zipped, tempfile.TemporaryDirectory() as folder:
            subprocess.run(['ditto', '-x', '-k', str(archive.resolve()), folder], check=True)
            detail = subprocess.run(['codesign', '-d', '-v', str(Path(folder) / 'Thimlet.app')], capture_output=True, text=True, check=True)
            if 'Signature=adhoc' not in detail.stderr:
                raise SystemExit('This private helper labels only ad-hoc assets; review signed releases separately')
        assets += [str(archive.resolve()), str(archive.with_suffix('.zip.sha256').resolve())]
    # Recheck privacy immediately before the mutation. No visibility mutation exists here.
    latest = gh_json(f'repos/{args.repo}')
    if latest['private'] is not True or latest['id'] != args.expected_repo_id:
        raise SystemExit('Repository changed during validation')
    notes = f'''Thimlet {version} — GPLv3 prerelease

This is a development preview.

Licensed under GNU GPL version 3 only (GPL-3.0-only). Personal and business use,
modification, sharing, and selling are permitted. Distributed derivatives must
remain under GPLv3 and provide their complete corresponding source.

Corresponding source (the same repository access as these private installers):
- [Thimlet source and build scripts](https://github.com/{args.repo}/tree/{args.commit})
- [Download Thimlet source ZIP](https://github.com/{args.repo}/archive/{args.commit}.zip)
- [Sparkle 2.10.1 source and build files](https://github.com/sparkle-project/Sparkle/tree/2.10.1)
- [Download Sparkle source ZIP](https://github.com/sparkle-project/Sparkle/archive/refs/tags/2.10.1.zip)

Sparkle and its bundled components retain their separate permissive licenses.

Download the ZIP for your CPU and its SHA-256 sidecar. Verify with `shasum -a 256 -c FILE.zip.sha256`, extract, and move Thimlet.app into Applications.

**Ad-hoc signed, not notarized.** macOS may require the per-app Open Anyway flow;
managed Macs may block installation. No Apple-verified developer identity is claimed.
macOS 14 is the deployment target, not a claim that all OS/hardware combinations
were tested. See README, docs/verification.md, Actions results, and CHANGELOG.md.

Attached archives passed checksum, extraction, version, Services, license, CPU,
executable-permission, and signature checks. Native CLI checks run only on a
matching host architecture. No existing app or settings are replaced by building.

Source commit: {args.commit}
'''
    with tempfile.TemporaryDirectory() as folder:
        notes_file = Path(folder) / 'notes.md'
        notes_file.write_text(notes)
        subprocess.run(['gh', 'release', 'create', tag, '--repo', args.repo, '--target', args.commit,
                        '--draft', '--prerelease', '--latest=false', '--title', f'Thimlet {version} preview',
                        '--notes-file', str(notes_file), *assets], check=True)
    # Keep failed uploads as a private draft. Publish only after every asset is present.
    release = get_draft_release(args.repo, tag)
    if release['target_commitish'] != args.commit:
        raise SystemExit('Draft source commit differs; leaving it unpublished')
    if {a['name'] for a in release['assets']} != {Path(a).name for a in assets}:
        raise SystemExit('Draft asset set differs; leaving it private and unpublished')
    latest = gh_json(f'repos/{args.repo}')
    if latest['private'] is not True or latest['id'] != args.expected_repo_id:
        raise SystemExit('Repository changed; leaving release draft')
    subprocess.run(['gh', 'release', 'edit', tag, '--repo', args.repo, '--draft=false', '--prerelease', '--latest=false'], check=True)
    print(f'Private prerelease: https://github.com/{args.repo}/releases/tag/{tag}')


if __name__ == '__main__':
    main()

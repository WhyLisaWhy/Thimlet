#!/usr/bin/env python3
"""Find the checksum-verified SwiftPM artifact regardless of checkout directory name."""
import argparse
from pathlib import Path
parser = argparse.ArgumentParser()
parser.add_argument('build', type=Path)
parser.add_argument('--tools', action='store_true')
args = parser.parse_args()
roots = list((args.build / 'artifacts').glob('*/Sparkle/Sparkle.xcframework'))
if len(roots) != 1:
    raise SystemExit('Resolve the pinned Sparkle dependency first; expected one artifact')
root = roots[0].parent
print((root / 'bin' if args.tools else root / 'Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework').resolve())

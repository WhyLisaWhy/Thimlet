"""Validate framework symlinks without allowing archive extraction through them."""
import posixpath
from pathlib import PurePosixPath
import stat


def validate_members(members, app_name='PersonalBoost.app'):
    """members maps canonical POSIX names to (file type, symlink target or None)."""
    framework = app_name + '/Contents/Frameworks/Sparkle.framework/'
    for name, (kind, target) in members.items():
        path = PurePosixPath(name)
        if (path.is_absolute() or '..' in path.parts or not path.parts or path.parts[0] != app_name
                or str(path) != name or kind not in {stat.S_IFREG, stat.S_IFDIR, stat.S_IFLNK}):
            raise ValueError('Unsafe bundle entry: ' + name)
        if any(members.get(str(parent), (None,))[0] == stat.S_IFLNK for parent in path.parents):
            raise ValueError('Archive entry descends through a symlink: ' + name)
        if kind == stat.S_IFLNK:
            if not name.startswith(framework) or not target or target.startswith('/') or '\x00' in target:
                raise ValueError('Unsafe framework symlink: ' + name)
            resolved = posixpath.normpath(posixpath.join(posixpath.dirname(name), target))
            seen = {name}
            # Resolve each link component against the archive graph, never the host filesystem.
            for _ in range(len(members) + 1):
                if not resolved.startswith(framework):
                    raise ValueError('Framework symlink escapes its framework: ' + name)
                parts = PurePosixPath(resolved).parts
                for index in range(1, len(parts) + 1):
                    prefix = '/'.join(parts[:index])
                    entry = members.get(prefix)
                    if entry and entry[0] == stat.S_IFLNK:
                        if prefix in seen:
                            raise ValueError('Cyclic framework symlink: ' + name)
                        seen.add(prefix)
                        if not entry[1] or entry[1].startswith('/'):
                            raise ValueError('Unsafe framework symlink target')
                        resolved = posixpath.normpath(posixpath.join(posixpath.dirname(prefix), entry[1], *parts[index:]))
                        break
                else:
                    if resolved not in members and not any(p.startswith(resolved + '/') for p in members):
                        raise ValueError('Dangling framework symlink: ' + name)
                    break
            else:
                raise ValueError('Excessive framework link depth')

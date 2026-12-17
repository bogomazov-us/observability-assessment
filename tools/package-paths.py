# SPDX-License-Identifier: Apache-2.0
"""Resolve package exclusions once, before extracting any delivery sources."""
import os
from pathlib import Path
import subprocess
import sys


def stores(root, sha):
    """Protect both the recorded commit and a live record outside the manifest folder."""
    record = root / "replay/retention.yml"
    name = record.relative_to(root).as_posix()

    def git(*args):
        return subprocess.check_output(["git", "-C", root, *args])

    def records():
        entry = git("ls-tree", sha, "--", name)
        if entry:
            if entry.split()[0] not in (b"100644", b"100755"):
                sys.exit("package: replay/retention.yml must be a regular file")
            yield git("cat-file", "blob", f"{sha}:{name}")
        if record.parent.is_symlink() or record.is_symlink():
            sys.exit("package: symbolic link in replay/retention.yml")
        try:
            record.stat()
        except FileNotFoundError:
            return
        if not record.is_file():
            sys.exit("package: replay/retention.yml must be a regular file")
        yield record.read_bytes()

    for data in set(records()):
        # Use replay's duplicate-key and scalar rules. Delivery does not require
        # unexpired leave, a live store or an active replay.
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import replay
        try:
            doc = replay.yaml.load(data.decode("utf-8"), Loader=replay.Loader)
            store = Path(doc["store"].strip())
            if not store.is_absolute():
                raise ValueError
            yield store
        except (KeyError, ValueError, TypeError, AttributeError, OverflowError, replay.yaml.YAMLError):
            sys.exit("package: cannot identify the store in replay/retention.yml")


def main():
    repo, sha, manifest, outdir = sys.argv[1:]
    root = Path(repo).resolve()
    paths = {root / "replay", *stores(root, sha)}
    # A committed path names a Git tree entry, even if the work tree now has
    # a link in its place. Retain both the lexical and resolved store roots.
    excluded = {p for directory in paths for p in (Path(os.path.abspath(directory)), directory.resolve())}
    for arg in (manifest, outdir):
        for path in (Path(os.path.abspath(arg)), Path(arg).resolve()):
            if any(path.is_relative_to(d) for d in excluded):
                sys.exit(f"package: {arg} is under replay/ or the replay store")
    for directory in excluded:
        if root.is_relative_to(directory):
            sys.exit("package: repository lies inside the replay store")
        if directory != root / "replay" and directory.is_relative_to(root):
            sys.stdout.buffer.write(os.fsencode(directory.relative_to(root)) + b"\0")


if __name__ == "__main__":
    main()

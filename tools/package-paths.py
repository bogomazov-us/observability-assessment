# SPDX-License-Identifier: Apache-2.0
"""Protect replay data during package extraction, publication and engagement init."""
import os
from pathlib import Path
import subprocess
import sys


def records(root, sha, name):
    """Read both the pinned commit and the live metadata outside the delivery subtree."""
    record = root / name

    def git(*args):
        return subprocess.check_output(["git", "-C", root, *args])

    entry = git("ls-tree", sha, "--", name)
    if entry:
        if entry.split()[0] not in (b"100644", b"100755"):
            sys.exit(f"package: {name} must be a regular file")
        yield git("cat-file", "blob", f"{sha}:{name}")
    if record.parent.is_symlink() or record.is_symlink():
        sys.exit(f"package: symbolic link in {name}")
    try:
        record.stat()
    except FileNotFoundError:
        return
    if not record.is_file():
        sys.exit(f"package: {name} must be a regular file")
    yield record.read_bytes()


def protected_paths(root, sha):
    # Leave may have expired, changed or gone. The deletion inventory retains
    # earlier stores and registered workspaces independently of the live leave.
    for name in ("replay/retention.yml", "replay/inventory.yml"):
        for data in set(records(root, sha, name)):
            sys.path.insert(0, str(Path(__file__).resolve().parent))
            import replay
            try:
                doc = replay.yaml.load(data.decode("utf-8"), Loader=replay.Loader)
                if name == "replay/retention.yml":
                    paths = [doc["store"].strip()]
                else:
                    if not isinstance(doc["stores"], list) or not isinstance(doc["workspaces"], list):
                        raise ValueError
                    paths = [s["store"] for s in doc["stores"]] + [w["path"] for w in doc["workspaces"]]
                for path in paths:
                    if not isinstance(path, str) or not Path(path).is_absolute():
                        raise ValueError
                    yield Path(path)
            except (KeyError, ValueError, TypeError, AttributeError, OverflowError, replay.yaml.YAMLError):
                sys.exit(f"package: cannot identify the protected paths in {name}")


def variants(path):
    return {Path(os.path.abspath(path)), Path(path).resolve()}


def within(path, directory):
    """Compare path components and existing ancestors, even for missing leaves
    or names with alternate spelling on a case-insensitive volume."""
    if path.is_relative_to(directory):
        return True
    try:
        target = directory.stat()
    except (FileNotFoundError, NotADirectoryError):
        return False
    for parent in (path, *path.parents):
        try:
            if os.path.samestat(parent.stat(), target):
                return True
        except (FileNotFoundError, NotADirectoryError):
            continue
    return False


def check_init(kit, repo, scratch, work, skills, obs, sre, *files):
    """Expand the destinations used by put, folders and the two skill installs
    before the first mkdir. A link can redirect a child of a safe work folder."""
    root = Path(repo)
    base = root / work
    protected = variants(root / "replay")
    targets = [scratch, base, base / "owner-questions.md", root / ".gitignore",
               *(root / f for f in files)]
    folders = [base / "findings"]
    if obs == "1":
        targets.append(base / "engagement-state.yml")
        folders.extend(base / f for f in ("progress", "captures", "exports", "spec"))
    if sre == "1":
        targets.extend([base / "sre", base / "sre/engagement-state.yml"])
        folders.extend(base / "sre" / f for f in ("progress", "exports", "targets"))
    targets.extend(folders)
    targets.extend(d / ".gitkeep" for d in folders)
    replacements = []
    if skills:
        dest = root / skills
        targets.append(dest)
        sources = [(Path(kit) / "tools/agent/skills", "oa-*" if obs == "1" else "oa-rule-*")]
        if sre == "1":
            sources.append((Path(kit) / "sre/agent/skills", "oa-*"))
        for source, pattern in sources:
            for skill in source.glob(pattern):
                if skill.is_dir():
                    target = dest / skill.name
                    targets.extend([target, target / "SKILL.md"])
                    replacements.append(target)
    for target in targets:
        for path in variants(target):
            if any(within(path, d) for d in protected):
                sys.exit("init: replay/ is reserved for replay")
    for target in replacements:
        if any(within(d, path) for path in variants(target) for d in protected):
            sys.exit("init: replay/ is reserved for replay")


def main():
    if sys.argv[1] == "--init":
        return check_init(*sys.argv[2:])
    repo, sha, manifest, outdir, *destinations = sys.argv[1:]
    root = Path(repo).resolve()
    paths = {root / "replay", *protected_paths(root, sha)}
    # A committed path names a Git tree entry, even if the work tree now has
    # a link in its place. Retain both the lexical and resolved store roots.
    excluded = {p for directory in paths for p in variants(directory)}
    for arg in (manifest, outdir):
        for path in variants(arg):
            if any(within(path, d) for d in excluded):
                sys.exit(f"package: {arg} is under replay/ or the replay store")
    # --replace moves an existing tree aside and later deletes it. Neither
    # final destination may contain a protected path or lie inside one.
    for dest in destinations:
        for path in variants(dest):
            if any(within(path, d) or within(d, path) for d in excluded):
                sys.exit(f"package: {dest} overlaps replay/ or the replay store")
    for directory in excluded:
        if within(root, directory):
            sys.exit("package: repository lies inside the replay store")
        # Send absolute names even when the spelling of the repository root
        # differs. take() checks existing ancestors by filesystem identity too.
        sys.stdout.buffer.write(os.fsencode(directory) + b"\0")


if __name__ == "__main__":
    main()

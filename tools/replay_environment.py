# SPDX-License-Identifier: Apache-2.0
"""Runner-side isolation check for replay preflight (3.2a).

Call under the launch lock, inside the same isolated boundary as the agent.
The trusted launcher supplies the ledger assessment, arm and run, and canonical
absolute Paths in that namespace. Mount just TYPE-RUN in a dedicated parent.
Use a fresh private home, the default tool home, no inherited system/user
configuration and a minimal environment. Supply only the final environment's
names (tuple(env)), never values. Authentication belongs at the approved
model endpoint outside this boundary.

Supply complete inventories from the runner's isolation configuration:
* repositories lists all visible repository roots, including the workspace.
* credential_files lists any present credential files outside the fresh home.
* store_roots lists every known store location, including the expected one
  even when unmounted. No store data is needed after prepare. This also
  excludes partial stores and both D14 indexes. Include any remapped exports.
* servers is a names-only projection of the effective tool configuration,
  including every scope and launch option, e.g. {"mcpServers": ()} for
  Claude or {"mcp_servers": ()} for Codex. Never supply raw configuration.
* network_attested is the operator's confirmation for this run that only
  the approved model endpoint is reachable.

Pass None for an unknown inventory. Never substitute empty defaults on error.
The launcher must keep the boundary fixed through execution and separately
verify the prepared tree (3.2b). Only () permits continuing preflight.
"""
import os
from pathlib import Path
import re
import stat
import subprocess


# An allowlist also denies new credential providers and config path overrides.
_ENVIRONMENT = frozenset({"HOME", "PATH", "USER", "LOGNAME", "LANG", "LC_ALL",
                          "LC_CTYPE", "TERM", "TZ", "TMPDIR", "PWD", "SHELL"})


def _claude(servers):
    return servers == {"mcpServers": ()}


def _codex(servers):
    return servers == {"mcp_servers": ()}


_ADAPTERS = {"claude": _claude, "codex": _codex}


def _canonical(path):
    return (isinstance(path, Path) and path.is_absolute()
            and path.resolve(strict=False) == path)


def _empty(path):
    """An empty directory or empty regular context file."""
    info = path.lstat()
    if stat.S_ISDIR(info.st_mode):
        return not any(path.iterdir())
    return stat.S_ISREG(info.st_mode) and info.st_size == 0


def _fresh_home(home, tool):
    # Known credentials such as .netrc, .aws/credentials, .ssh, .git-credentials
    # and tool auth files are refused by name alone, even if empty.
    for entry in home.iterdir():
        if entry.name != "." + tool or not stat.S_ISDIR(entry.lstat().st_mode):
            return False
        for child in entry.iterdir():
            if child.name not in {"memory", "sessions"} or not _empty(child):
                return False
    return True


def _hidden_store(root):
    if not _canonical(root):
        return False
    try:
        info = root.lstat()
    except FileNotFoundError:
        return True
    return stat.S_ISDIR(info.st_mode) and not any(root.iterdir())


def _local_only(workspace):
    git = workspace / ".git"
    if (not stat.S_ISDIR(git.lstat().st_mode)
            or not stat.S_ISREG((git / "config").lstat().st_mode)):
        return False
    # Refuse includes before Git can follow them. Exit 1 means no matching key.
    options = dict(cwd=workspace, stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                   timeout=5, check=False,
                   env={"PATH": os.defpath, "GIT_CONFIG_NOSYSTEM": "1",
                        "GIT_CONFIG_GLOBAL": os.devnull})
    config = subprocess.run(
        ["git", "config", "--file=.git/config", "--no-includes", "--name-only",
         "--get-regexp", r"^(include|includeif|extensions|remote)\."],
        stdout=subprocess.DEVNULL, **options,
    )
    if config.returncode != 1:
        return False
    result = subprocess.run(["git", "--git-dir=.git", "remote"], stdout=subprocess.PIPE, **options)
    return result.returncode == 0 and not result.stdout


def check_environment(*, assessment: str, arm: str, run: str, workspace: Path,
                      home: Path, environment_names: tuple[str, ...],
                      credential_files: tuple[Path, ...], tool: str,
                      servers: dict[str, tuple[str, ...]], repositories: tuple[Path, ...],
                      store_roots: tuple[Path, ...], network_attested: bool) -> tuple[str, ...]:
    """Return only fixed refusal messages. Never echo input, paths or exceptions."""
    reasons = []
    try:
        if (assessment not in ("observability", "sre") or arm not in ("baseline", "candidate")
                or not re.fullmatch(arm + r"-[1-9][0-9]*", run)
                or not _canonical(workspace) or workspace.name != f"{assessment}-{run}"
                or not stat.S_ISDIR(workspace.lstat().st_mode)):
            return ("invalid runner workspace or run identity",)
        if network_attested is not True:
            reasons.append("missing network isolation attestation")
        if (not isinstance(environment_names, tuple) or "HOME" not in environment_names
                or not _ENVIRONMENT.issuperset(environment_names)):
            reasons.append("unapproved or unknown runner environment")
        if credential_files != ():
            reasons.append("credential files present or unknown")
        if tool not in _ADAPTERS or not isinstance(servers, dict) or not _ADAPTERS[tool](servers):
            reasons.append("tool servers configured or unknown")
        elif not _canonical(home) or not _fresh_home(home, tool):
            reasons.append("runner home contains credentials, configuration or prior context")
        if repositories != (workspace,) or not _local_only(workspace):
            reasons.append("extra repository, Git remote or unknown Git configuration")
        if any(entry != workspace for entry in workspace.parent.iterdir()):
            reasons.append("another run or unexpected runner data visible")
        if (not isinstance(store_roots, tuple) or not store_roots
                or not all(_hidden_store(root) for root in store_roots)):
            reasons.append("store data visible or isolation unknown")
    except (OSError, RuntimeError, TypeError, ValueError, subprocess.SubprocessError):
        reasons.append("runner isolation could not be verified")
    return tuple(reasons)

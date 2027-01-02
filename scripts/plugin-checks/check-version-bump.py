#!/usr/bin/env python3
"""Fail a PR that changes a plugin without raising that plugin's `version`.

Each plugin's `.claude-plugin/plugin.json` carries a semver `version`, and Claude Code
serves an installed copy until that string changes. So a change to `plugins/<name>/**`
that leaves the version alone ships to nobody, silently: `claude plugin update` reports
"already at the latest version" while serving stale files (measured 2026-09-30; CLAUDE.md
§ Versioning). This gate turns that silent freeze into a red check.

Rules, per plugin directory touched between BASE and HEAD:
- every plugin.json at HEAD has a `version` of the form MAJOR.MINOR.PATCH;
- a plugin that exists at BASE must have a strictly HIGHER version at HEAD;
- a new plugin needs only a valid version; a deleted plugin needs nothing.
The marketplace entry must NOT carry a version: plugin.json wins over it silently.

Usage: check-version-bump.py [--root REPO_DIR] BASE_REF   |   check-version-bump.py --self-test
(--root, the marketplace repo to check, defaults to the current directory.)
"""
import json
import os
import re
import subprocess
import sys

SEMVER = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")
ROOT = "."


def git(*args):
    return subprocess.run(["git", "-C", ROOT, *args], capture_output=True, text=True, check=True).stdout


def version_at(ref, name):
    # Presence first: ls-tree prints nothing for a path absent at ref and fails only on a real
    # error, so a corrupt object or a bad ref fails the check instead of reading as "deleted".
    # Its pathspec is relative to the -C directory, like the show below.
    path = f"plugins/{name}/.claude-plugin/plugin.json"
    if not git("ls-tree", "--name-only", ref, "--", path).strip():
        return None, False  # plugin absent at ref
    return json.loads(git("show", f"{ref}:./{path}")).get("version"), True


def parse(v):
    m = SEMVER.match(v or "")
    return tuple(int(x) for x in m.groups()) if m else None


def judge(name, base_v, base_exists, head_v, head_exists):
    """Return an error string, or None when the plugin passes."""
    if not head_exists:
        return None
    if parse(head_v) is None:
        return f"plugins/{name}: version {head_v!r} is not MAJOR.MINOR.PATCH"
    if not base_exists:
        return None
    if base_v is None:  # the one-time move from versionless to versioned
        return None
    if parse(base_v) is None or parse(head_v) <= parse(base_v):
        return f"plugins/{name} changed but its version did not rise ({base_v} -> {head_v}); bump plugin.json"
    return None


def self_test():
    cases = [
        (("p", "1.0.0", True, "1.0.1", True), None),
        (("p", "1.0.0", True, "1.0.0", True), "did not rise"),
        (("p", "1.2.0", True, "1.1.9", True), "did not rise"),
        (("p", "1.0.0", True, "2.0.0", True), None),
        (("p", None, False, "1.0.0", True), None),  # new plugin
        (("p", None, False, "1.0", True), "not MAJOR.MINOR.PATCH"),
        (("p", None, True, "1.0.0", True), None),  # first versioning
        (("p", "1.0.0", True, None, True), "not MAJOR.MINOR.PATCH"),  # version removed
        (("p", "1.0.0", True, None, False), None),  # plugin deleted
        (("p", "1.9.0", True, "1.10.0", True), None),  # numeric, not string, compare
    ]
    fails = 0
    for args, want in cases:
        got = judge(*args)
        ok = (got is None) if want is None else (got is not None and want in got)
        if not ok:
            fails += 1
            print(f"FAIL {args}: want {want!r}, got {got!r}", file=sys.stderr)
    fails += not root_case()
    fails += not root_case("market")
    print(f"check-version-bump self-test: {len(cases) + 2 - fails}/{len(cases) + 2} passed")
    return fails == 0


def root_case(subdir=""):
    """--root: an unbumped change in a repo that is NOT the cwd must fail (git -C honours it), also
    when the marketplace sits in a subdirectory of the repo (diff --relative and <ref>:./ read it)."""
    import tempfile
    top = tempfile.mkdtemp()
    d = os.path.join(top, subdir) if subdir else top
    env = {**os.environ, "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t",
           "GIT_COMMITTER_EMAIL": "t@t", "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_SYSTEM": os.devnull}
    def sh(*a):
        subprocess.run(["git", "-C", top, *a], check=True, capture_output=True, env=env)
    pj = os.path.join(d, "plugins", "p", ".claude-plugin")
    os.makedirs(pj)
    os.makedirs(os.path.join(d, ".claude-plugin"), exist_ok=True)
    with open(os.path.join(d, ".claude-plugin", "marketplace.json"), "w") as f:
        json.dump({"plugins": [{"name": "p"}]}, f)
    with open(os.path.join(pj, "plugin.json"), "w") as f:
        json.dump({"name": "p", "version": "1.0.0"}, f)
    sh("init", "-q", "-b", "main"); sh("add", "-A"); sh("commit", "-qm", "base")
    with open(os.path.join(d, "plugins", "p", "README.md"), "w") as f:
        f.write("changed\n")
    sh("add", "-A"); sh("commit", "-qm", "change without a bump")
    r = subprocess.run([sys.executable, "-I", os.path.abspath(__file__), "--root", d, "HEAD~1"],
                       capture_output=True, text=True, cwd=tempfile.mkdtemp(), env=env)
    ok = r.returncode == 1 and "did not rise" in r.stderr
    if not ok:
        print(f"FAIL --root case {subdir or '(top)'}: rc={r.returncode} stderr={r.stderr!r}", file=sys.stderr)
    return ok


def main():
    global ROOT
    argv = sys.argv[1:]
    if argv == ["--self-test"]:
        sys.exit(0 if self_test() else 1)
    if len(argv) == 3 and argv[0] == "--root":
        ROOT = argv[1]
        argv = argv[2:]
    if len(argv) != 1:
        sys.exit(__doc__)
    base = git("merge-base", argv[0], "HEAD").strip()
    changed = git("diff", "--name-only", "--relative", base, "HEAD", "--", "plugins/").split()
    names = sorted({p.split("/")[1] for p in changed if p.count("/") >= 2})

    errors = []
    market = json.loads(open(os.path.join(ROOT, ".claude-plugin", "marketplace.json")).read())
    for e in market["plugins"]:
        if "version" in e:
            errors.append(f"marketplace entry {e['name']!r} carries a version; keep it in plugin.json only")
    for name in names:
        bv, be = version_at(base, name)
        hv, he = version_at("HEAD", name)
        err = judge(name, bv, be, hv, he)
        if err:
            errors.append(err)
    for e in errors:
        print(f"::error::{e}", file=sys.stderr)
    print(f"check-version-bump: {len(names)} changed plugin(s) checked against {base[:12]}, {len(errors)} error(s)")
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()

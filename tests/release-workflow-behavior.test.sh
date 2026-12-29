#!/usr/bin/env bash
# Behavioral tests for tag-release.yml and release.yml. Each test runs the
# workflow steps in a temporary repository with a local bare remote and a fake
# gh CLI. The helper scripts have their own tests in tag-release.test.sh and
# pin-release-refs.test.sh.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

py=python3
if ! python3 -c 'import yaml' 2>/dev/null; then
  python3 -m venv "$tmp/venv" >/dev/null
  "$tmp/venv/bin/pip" install --quiet 'pyyaml==6.0.2'
  py="$tmp/venv/bin/python"
fi

"$py" - "$root" <<'PY'
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest

import yaml

ROOT = pathlib.Path(sys.argv[1])
TAG_WORKFLOW = yaml.safe_load((ROOT / ".github/workflows/tag-release.yml").read_text())
MAJOR_WORKFLOW = yaml.safe_load((ROOT / ".github/workflows/release.yml").read_text())

CHANGELOG = """# Changelog

## [Unreleased]

- Pending change

## [3.2.1] - 2026-10-02

### Added

- Current release: useful change

## [3.2.0] - 2026-10-01

### Fixed

- Previous release fix
"""

WORKFLOW = """name: fixture
on: workflow_dispatch
jobs:
  example:
    runs-on: ubuntu-latest
    steps:
      - uses: LLazyEmail/documentation-actions/actions/demo@main
      - uses: actions/checkout@v4
"""

FAKE_GH = r"""#!/usr/bin/env python3
import json, os, pathlib, sys

base = pathlib.Path(os.environ["FIXTURE_BASE"])
args = sys.argv[1:]
state = base / "releases.json"
releases = json.loads(state.read_text()) if state.exists() else {}
with (base / "gh-calls.jsonl").open("a") as f:
    f.write(json.dumps(args) + "\n")

if len(args) == 3 and args[:2] == ["release", "view"]:
    sys.exit(0 if args[2] in releases else 1)
if len(args) == 7 and args[:2] == ["release", "create"]:
    if os.environ.get("FAKE_GH_FAIL_CREATE"):
        print("simulated release creation failure", file=sys.stderr)
        sys.exit(1)
    if args[3] != "--title" or args[5] != "--notes-file":
        sys.exit(90)
    if args[2] in releases:
        sys.exit(1)
    releases[args[2]] = {
        "title": args[4],
        "notes": pathlib.Path(args[6]).read_text(),
    }
    state.write_text(json.dumps(releases))
    sys.exit(0)
print("unexpected gh command: " + repr(args), file=sys.stderr)
sys.exit(91)
"""


class ReleaseWorkflowTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="release workflow ")
        self.addCleanup(self.temp.cleanup)
        self.base = pathlib.Path(self.temp.name)
        self.repo = self.base / "repo"
        self.remote = self.base / "remote.git"
        self.runner = self.base / "runner"
        self.bin = self.base / "bin"
        for p in (self.repo / "scripts", self.repo / ".github/workflows",
                  self.repo / "actions/demo", self.runner, self.bin):
            p.mkdir(parents=True)

        # Do not inherit the caller's Git configuration or credentials.
        self.env = {
            k: v for k, v in os.environ.items()
            if not k.startswith("GIT_") and k not in ("GH_TOKEN", "GITHUB_TOKEN")
        }
        self.env.update({
            "GIT_CONFIG_NOSYSTEM": "1",
            "GIT_CONFIG_GLOBAL": os.devnull,
            "GIT_TERMINAL_PROMPT": "0",
            "HOME": str(self.base),
            "PATH": str(self.bin) + os.pathsep + os.environ["PATH"],
            "FIXTURE_BASE": str(self.base),
            "RUNNER_TEMP": str(self.runner),
            "GITHUB_OUTPUT": str(self.runner / "output"),
            "GITHUB_STEP_SUMMARY": str(self.runner / "summary"),
            "GH_TOKEN": "fixture-token",
        })
        gh = self.bin / "gh"
        gh.write_text(FAKE_GH)
        gh.chmod(0o755)

        for name in ("changelog-latest-version.sh", "changelog-section.sh",
                     "pin-release-refs.sh"):
            shutil.copy2(ROOT / "scripts" / name, self.repo / "scripts" / name)
        (self.repo / "CHANGELOG.md").write_text(CHANGELOG)
        self.workflow_file = self.repo / ".github/workflows/reusable-demo.yml"
        self.workflow_file.write_text(WORKFLOW)
        (self.repo / "actions/demo/action.yml").write_text(
            "name: demo\nruns:\n  using: composite\n  steps: []\n"
        )
        (self.repo / "README.md").write_text(
            "Example: LLazyEmail/documentation-actions/actions/demo@main\n"
        )

        self.git("init", "-q", "--bare", str(self.remote))
        self.git("init", "-q")
        self.git("symbolic-ref", "HEAD", "refs/heads/main")
        self.git("config", "user.name", "Fixture")
        self.git("config", "user.email", "fixture@example.invalid")
        self.git("remote", "add", "origin", str(self.remote))
        self.git("add", ".")
        self.git("commit", "-q", "-m", "Initial release")
        self.initial = self.git("rev-parse", "HEAD")
        self.git("tag", "v3.2.0")
        self.git("tag", "v3")
        self.git("tag", "v2")
        (self.repo / "feature.txt").write_text("new feature\n")
        self.git("add", "feature.txt")
        self.git("commit", "-q", "-m", "Prepare new release")
        self.main = self.git("rev-parse", "HEAD")
        self.git("push", "-q", "origin", "main", "--tags")

    def run_cmd(self, args, env=None, check=True):
        result = subprocess.run(
            args, cwd=self.repo, env=env or self.env, text=True,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30,
        )
        if check and result.returncode != 0:
            self.fail(
                f"command failed ({result.returncode}): {args}\n"
                f"{result.stdout}\n{result.stderr}"
            )
        return result

    def git(self, *args):
        return self.run_cmd(["git", *args]).stdout.strip()

    def remote_refs(self, kind=None):
        out = self.git("ls-remote", "--refs", "origin")
        refs = {}
        for line in out.splitlines():
            sha, ref = line.split("\t")
            if kind is None or ref.startswith(f"refs/{kind}/"):
                refs[ref] = sha
        return refs

    def remote_commit(self, tag):
        self.git("fetch", "-q", "--force", "origin",
                 f"refs/tags/{tag}:refs/remotes/origin/check-{tag}")
        return self.git("rev-parse", f"refs/remotes/origin/check-{tag}^{{commit}}")

    def releases(self):
        p = self.base / "releases.json"
        return json.loads(p.read_text()) if p.exists() else {}

    def calls(self):
        p = self.base / "gh-calls.jsonl"
        if not p.exists():
            return []
        return [json.loads(line) for line in p.read_text().splitlines()]

    def publish_existing_release(self):
        (self.base / "releases.json").write_text(json.dumps({
            "v3.2.1": {"title": "Existing title", "notes": "Existing notes"}
        }))

    def condition(self, value, outputs):
        if value is None:
            return True
        # Every condition in the release job is a conjunction of output
        # comparisons. Fail if the workflow introduces another expression.
        for part in value.split("&&"):
            m = re.fullmatch(
                r"\s*steps\.v\.outputs\.(\w+)\s*(==|!=)\s*'([^']*)'\s*", part
            )
            if not m:
                self.fail(f"unsupported workflow condition: {value}")
            key, op, expected = m.groups()
            equal = outputs.get(key, "") == expected
            if equal != (op == "=="):
                return False
        return True

    def execute(self, step, env):
        self.assertIn("run", step)
        result = self.run_cmd(
            ["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", step["run"]],
            env=env, check=False,
        )
        self.logs.append(result.stdout + result.stderr)
        return result.returncode

    def release(self, pinned=False):
        # Start each run from a fresh checkout state, as CI does.
        self.git("reset", "-q", "--hard", self.main)
        self.git("checkout", "-q", "main")
        self.logs = []
        self.executed = []
        self.outputs = {}
        for name in ("output", "summary", "RELEASE_NOTES.md"):
            p = self.runner / name
            if p.exists():
                p.unlink()
        (self.runner / "output").touch()
        (self.runner / "summary").touch()
        status = 0
        for step in TAG_WORKFLOW["jobs"]["tag"]["steps"]:
            if "uses" in step:
                self.assertTrue(step["uses"].startswith("actions/checkout@"))
                continue
            if not self.condition(step.get("if"), self.outputs):
                continue
            name = step["name"]
            self.executed.append(name)
            env = dict(self.env)
            for key, value in step.get("env", {}).items():
                values = {
                    "${{ github.token }}": "fixture-token",
                    "${{ secrets.RELEASE_PIN_TOKEN != '' }}": str(pinned).lower(),
                    "${{ steps.v.outputs.tag }}": self.outputs.get("tag", ""),
                }
                self.assertIn(value, values, f"unknown environment expression in {name}")
                env[key] = values[value]

            rendered = dict(step)

            def substitute(match):
                key = match.group(1).strip()
                prefix = "steps.v.outputs."
                self.assertTrue(key.startswith(prefix), f"unknown expression: {key}")
                return self.outputs[key[len(prefix):]]

            rendered["run"] = re.sub(r"\$\{\{\s*(.*?)\s*\}\}", substitute, step["run"])
            if step.get("id"):
                self.assertEqual(step["id"], "v")
            status = self.execute(rendered, env)
            if step.get("id") == "v":
                self.outputs = dict(
                    line.split("=", 1)
                    for line in (self.runner / "output").read_text().splitlines()
                )
            if status != 0:
                break
        self.assertEqual(
            self.remote_refs("heads"), {"refs/heads/main": self.main},
            "release workflow must not push or create branches",
        )
        return status

    def assert_success(self, status):
        self.assertEqual(status, 0, "\n".join(self.logs))

    def move_major(self, tag):
        self.logs = []
        steps = [
            s for s in MAJOR_WORKFLOW["jobs"]["move-major-tag"]["steps"]
            if "run" in s
        ]
        self.assertEqual(len(steps), 1)
        env = dict(self.env, TAG=tag)
        return self.execute(steps[0], env)

    def reject_pushes_to(self, ref):
        hook = self.remote / "hooks/pre-receive"
        hook.write_text(
            "#!/usr/bin/env bash\n"
            "while read -r old new ref; do\n"
            f'  if [[ "$ref" == "{ref}" ]]; then\n'
            '    echo "simulated push rejection" >&2\n'
            "    exit 1\n"
            "  fi\n"
            "done\n"
        )
        hook.chmod(0o755)

    def test_unreleased_only_changelog_skips_release(self):
        (self.repo / "CHANGELOG.md").write_text(
            "# Changelog\n\n## [Unreleased]\n\n- Pending change\n"
        )
        self.git("add", "CHANGELOG.md")
        self.git("commit", "-q", "-m", "Use unreleased changelog")
        self.main = self.git("rev-parse", "HEAD")
        self.git("push", "-q", "origin", "main")
        before = self.remote_refs()
        self.assert_success(self.release())
        self.assertEqual(self.outputs, {"skip": "true"})
        self.assertEqual(self.executed, ["Read newest changelog version"])
        self.assertEqual(self.calls(), [])
        self.assertEqual(self.remote_refs(), before)

    def test_missing_changelog_fails_without_publishing(self):
        (self.repo / "CHANGELOG.md").unlink()
        self.git("add", "-u")
        self.git("commit", "-q", "-m", "Remove changelog")
        self.main = self.git("rev-parse", "HEAD")
        self.git("push", "-q", "origin", "main")
        before = self.remote_refs()
        self.assertNotEqual(self.release(), 0)
        self.assertIn("file not found", "\n".join(self.logs))
        self.assertEqual(self.calls(), [])
        self.assertEqual(self.remote_refs(), before)

    def test_default_release_tags_main_and_only_previews_pinning(self):
        self.assert_success(self.release())
        self.assertEqual(self.remote_commit("v3.2.1"), self.main)
        self.assertEqual(self.git("cat-file", "-t", "refs/tags/v3.2.1"), "tag")
        self.assertEqual(self.remote_commit("v3"), self.main)
        self.assertEqual(self.remote_commit("v2"), self.initial)
        self.assertEqual(self.remote_commit("v3.2.0"), self.initial)
        self.assertEqual(self.workflow_file.read_text(), WORKFLOW)
        self.assertEqual(self.git("status", "--porcelain"), "")
        log = "\n".join(self.logs)
        self.assertIn("::warning::RELEASE_PIN_TOKEN is not set", log)
        self.assertIn("dry run, nothing written", log)

    def test_release_notes_contain_only_the_current_version(self):
        self.assert_success(self.release())
        expected = "### Added\n\n- Current release: useful change"
        self.assertEqual(set(self.releases()), {"v3.2.1"})
        published = self.releases()["v3.2.1"]
        self.assertEqual(published["title"], "v3.2.1")
        self.assertEqual(published["notes"].strip(), expected)
        self.assertEqual(
            (self.runner / "summary").read_text().strip(),
            "## Release notes for v3.2.1\n\n\n" + expected,
        )
        self.assertEqual(self.calls(), [
            ["release", "view", "v3.2.1"],
            ["release", "create", "v3.2.1", "--title", "v3.2.1",
             "--notes-file", str(self.runner / "RELEASE_NOTES.md")],
        ])

    def test_opt_in_pinning_creates_a_detached_release_commit(self):
        self.assert_success(self.release(pinned=True))
        pinned = self.remote_commit("v3.2.1")
        self.assertNotEqual(pinned, self.main)
        self.assertEqual(self.git("rev-parse", f"{pinned}^"), self.main)
        self.assertEqual(self.remote_commit("v3"), pinned)
        self.assertEqual(self.git("rev-parse", "main"), self.main)
        self.assertEqual(self.git("cat-file", "-t", "refs/tags/v3.2.1"), "tag")
        content = self.git("show", f"{pinned}:.github/workflows/reusable-demo.yml")
        self.assertIn("LLazyEmail/documentation-actions/actions/demo@v3.2.1", content)
        self.assertIn("actions/checkout@v4", content)
        self.assertIn(
            "@main", self.git("show", "main:.github/workflows/reusable-demo.yml")
        )
        self.assertEqual(
            self.git("diff", "--name-only", self.main, pinned),
            ".github/workflows/reusable-demo.yml",
        )
        self.assertIn("### Pinned refs for v3.2.1", (self.runner / "summary").read_text())
        self.assertIn("v3.2.1", self.releases())

    def test_opt_in_pinning_with_nothing_to_pin_tags_main(self):
        self.workflow_file.write_text(
            WORKFLOW.replace(
                "LLazyEmail/documentation-actions/actions/demo@main",
                "LLazyEmail/documentation-actions/actions/demo@v3.2.0",
            )
        )
        self.git("add", str(self.workflow_file))
        self.git("commit", "-q", "-m", "Leave no main references")
        self.main = self.git("rev-parse", "HEAD")
        self.git("push", "-q", "origin", "main")
        self.assert_success(self.release(pinned=True))
        self.assertIn("Nothing to pin", "\n".join(self.logs))
        self.assertEqual(self.remote_commit("v3.2.1"), self.main)
        self.assertEqual(self.remote_commit("v3"), self.main)

    def test_invalid_pinning_target_stops_with_and_without_token(self):
        self.workflow_file.write_text(
            WORKFLOW.replace("actions/demo@main", "actions/missing@main")
        )
        self.git("add", str(self.workflow_file))
        self.git("commit", "-q", "-m", "Introduce missing action reference")
        self.main = self.git("rev-parse", "HEAD")
        self.git("push", "-q", "origin", "main")
        before = self.remote_refs()
        for pinned in (False, True):
            with self.subTest(pinned=pinned):
                self.assertNotEqual(self.release(pinned=pinned), 0)
                self.assertIn("does not exist", "\n".join(self.logs))
                self.assertEqual(self.executed[-1], "Pin own refs to the release")
                self.assertEqual(self.remote_refs(), before)
                self.assertEqual(self.releases(), {})

    def test_repeated_run_preserves_existing_pinned_tag_and_release(self):
        self.assert_success(self.release(pinned=True))
        before = self.remote_refs()
        releases = self.releases()
        self.assert_success(self.release(pinned=True))
        self.assertEqual(
            self.executed,
            ["Read newest changelog version", "Move floating major tag"],
        )
        self.assertEqual(self.remote_refs(), before)
        self.assertEqual(self.releases(), releases)
        self.assertEqual(self.outputs["tag_exists"], "true")
        self.assertEqual(self.outputs["release_exists"], "true")

    def test_existing_tag_gets_a_missing_release_without_moving(self):
        # The existing tag deliberately points at an older commit.
        self.git("tag", "v3.2.1", self.initial)
        self.git("push", "-q", "origin", "refs/tags/v3.2.1")
        self.assert_success(self.release(pinned=True))
        self.assertEqual(self.remote_commit("v3.2.1"), self.initial)
        self.assertEqual(self.remote_commit("v3"), self.initial)
        self.assertNotIn("Pin own refs to the release", self.executed)
        self.assertNotIn("Create annotated tag", self.executed)
        self.assertIn("Current release", self.releases()["v3.2.1"]["notes"])

    def test_existing_release_is_preserved_when_its_tag_is_missing(self):
        self.publish_existing_release()
        before = self.releases()
        self.assert_success(self.release())
        self.assertEqual(self.remote_commit("v3.2.1"), self.main)
        self.assertEqual(self.releases(), before)
        self.assertEqual(self.calls(), [["release", "view", "v3.2.1"]])
        self.assertNotIn("Extract release notes", self.executed)

    def test_failed_publication_can_be_retried_without_recreating_tag(self):
        self.env["FAKE_GH_FAIL_CREATE"] = "1"
        self.assertNotEqual(self.release(pinned=True), 0)
        self.assertEqual(self.executed[-1], "Publish GitHub Release")
        tagged = self.remote_refs("tags")["refs/tags/v3.2.1"]
        self.assertEqual(self.remote_commit("v3"), self.initial)
        self.assertEqual(self.releases(), {})

        del self.env["FAKE_GH_FAIL_CREATE"]
        self.assert_success(self.release(pinned=True))
        self.assertEqual(self.remote_refs("tags")["refs/tags/v3.2.1"], tagged)
        self.assertIn("v3.2.1", self.releases())
        self.assertEqual(
            self.remote_commit("v3"), self.remote_commit("v3.2.1")
        )

    def test_rejected_tag_push_prevents_release_and_major_update(self):
        self.reject_pushes_to("refs/tags/v3.2.1")
        before = self.remote_refs()
        self.assertNotEqual(self.release(), 0)
        self.assertEqual(self.executed[-1], "Create annotated tag")
        self.assertEqual(self.remote_refs(), before)
        self.assertEqual(self.releases(), {})

    def test_new_major_version_does_not_move_previous_major(self):
        (self.repo / "CHANGELOG.md").write_text(
            CHANGELOG.replace("## [3.2.1]", "## [4.0.0]")
        )
        self.git("add", "CHANGELOG.md")
        self.git("commit", "-q", "-m", "Prepare major release")
        self.main = self.git("rev-parse", "HEAD")
        self.git("push", "-q", "origin", "main")
        self.assert_success(self.release())
        self.assertEqual(self.remote_commit("v4.0.0"), self.main)
        self.assertEqual(self.remote_commit("v4"), self.main)
        self.assertEqual(self.remote_commit("v3"), self.initial)

    def test_manual_release_moves_major_to_annotated_tag_commit(self):
        self.git("tag", "-a", "v3.2.1", "-m", "Release")
        self.git("push", "-q", "origin", "refs/tags/v3.2.1")
        self.assertNotEqual(
            self.git("rev-parse", "refs/tags/v3.2.1"), self.main
        )
        self.assert_success(self.move_major("v3.2.1"))
        self.assertEqual(self.remote_commit("v3"), self.main)
        self.assertEqual(self.remote_commit("v2"), self.initial)
        self.assertEqual(self.remote_refs("heads"), {"refs/heads/main": self.main})

    def test_non_stable_release_names_leave_major_tags_unchanged(self):
        before = self.remote_refs()
        for tag in ("v3.2.1-rc.1", "3.2.1", "v3.2", "latest", "v3.2.1+build"):
            with self.subTest(tag=tag):
                self.assert_success(self.move_major(tag))
                self.assertIn("nothing to move", "\n".join(self.logs))
                self.assertEqual(self.remote_refs(), before)

    def test_manual_release_fails_for_missing_tag_or_rejected_push(self):
        before = self.remote_refs()
        self.assertNotEqual(self.move_major("v3.2.1"), 0)
        self.assertEqual(self.remote_refs(), before)
        self.git("tag", "v3.2.1", self.main)
        self.reject_pushes_to("refs/tags/v3")
        self.assertNotEqual(self.move_major("v3.2.1"), 0)
        self.assertEqual(self.remote_refs(), before)
        self.assertNotIn("Moved v3", "\n".join(self.logs))


if __name__ == "__main__":
    program = unittest.main(argv=[sys.argv[0], "-v"], exit=False)
    sys.exit(0 if program.result.wasSuccessful() else 1)
PY

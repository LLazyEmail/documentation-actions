#!/usr/bin/env bash
# Schema contracts for workflows, reusable workflow interfaces, composite
# actions, the actions index, and third-party dependency pins.
# Generated-workflow and manifest consistency are covered by gen-workflows.test.sh.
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
import pathlib
import re
import sys
import unittest

import yaml

ROOT = pathlib.Path(sys.argv[1])
OWN = "LLazyEmail/documentation-actions"

# These reusable workflows inherit token permissions from their callers.
INHERITED_PERMISSIONS = {
    ".github/workflows/reusable-awesome-checks.yml",
    ".github/workflows/reusable-awesome-list-checks.yml",
    ".github/workflows/reusable-link-check.yml",
    ".github/workflows/reusable-markdownlint.yml",
    ".github/workflows/reusable-npm-check.yml",
    ".github/workflows/reusable-npm-script-check.yml",
}

# PR #230 pins these two cache steps. Accept either form so the PRs can merge
# independently; every other reference must already be pinned.
PENDING_PINS = {
    "actions/cache/restore@v4",
    "actions/cache/save@v4",
}


class UniqueLoader(yaml.SafeLoader):
    pass


def unique_mapping(loader, node, deep=False):
    result = {}
    for key_node, value_node in node.value:
        key = loader.construct_object(key_node, deep=deep)
        if key in result:
            raise ValueError(
                f"duplicate YAML key {key!r} at line {key_node.start_mark.line + 1}"
            )
        result[key] = loader.construct_object(value_node, deep=deep)
    return result


UniqueLoader.add_constructor(
    yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, unique_mapping
)


def nonempty(value):
    return isinstance(value, str) and bool(value.strip())


WORKFLOWS = sorted(
    p.relative_to(ROOT).as_posix()
    for p in (ROOT / ".github/workflows").iterdir()
    if p.is_file() and p.suffix in (".yml", ".yaml")
)
ACTIONS = sorted(
    [
        p.relative_to(ROOT).as_posix()
        for pattern in ("action.yml", "action.yaml")
        for p in (ROOT / "actions").rglob(pattern)
    ]
    + [name for name in ("action.yml", "action.yaml") if (ROOT / name).is_file()]
)
FILES = WORKFLOWS + ACTIONS
TEXTS = {p: (ROOT / p).read_text() for p in FILES}
DOCS = {p: yaml.load(text, Loader=UniqueLoader) for p, text in TEXTS.items()}


def triggers(doc):
    # YAML 1.1 parses the unquoted key "on" as True.
    on = doc.get("on", doc.get(True))
    if isinstance(on, str):
        return {on: None}
    if isinstance(on, list):
        return {event: None for event in on}
    return on if isinstance(on, dict) else {}


def reusable():
    return {
        p: DOCS[p]
        for p in WORKFLOWS
        if pathlib.Path(p).name.startswith("reusable-") or "workflow_call" in triggers(DOCS[p])
    }


def call(doc):
    return triggers(doc).get("workflow_call") or {}


def groups():
    """Yield each independent scope: a workflow job or a composite action."""
    for p in WORKFLOWS:
        for jid, job in (DOCS[p].get("jobs") or {}).items():
            yield p, f"{p}:{jid}", job, job.get("steps") or []
    for p in ACTIONS:
        yield p, p, DOCS[p], (DOCS[p].get("runs") or {}).get("steps") or []


def strings(value):
    if isinstance(value, str):
        yield value
    elif isinstance(value, dict):
        for k, v in value.items():
            yield from strings(k)
            yield from strings(v)
    elif isinstance(value, list):
        for v in value:
            yield from strings(v)


def conditions(value):
    if isinstance(value, dict):
        for k, v in value.items():
            if k == "if" and isinstance(v, str):
                yield v
            else:
                yield from conditions(v)
    elif isinstance(value, list):
        for v in value:
            yield from conditions(v)


def expressions(value):
    for s in strings(value):
        for m in re.finditer(r"\$\{\{(.*?)\}\}", s, re.S):
            yield m.group(1)
    for s in conditions(value):
        if "$" + "{{" not in s:
            yield s


def context_refs(value, context):
    result = set()
    for expression in expressions(value):
        # Ignore context-looking text inside quoted string literals.
        unquoted = re.sub(r"'(?:[^']|'')*'", "''", expression)
        for m in re.finditer(
            r"(?<![\w.-])" + re.escape(context) + r"\.([A-Za-z_][\w-]*)", unquoted
        ):
            result.add(m.group(1))
        for m in re.finditer(
            r"(?<![\w.-])" + re.escape(context) + r"\[\s*'([^']+)'\s*\]", expression
        ):
            result.add(m.group(1))
    return result


def resolve_internal(uses):
    if uses.startswith("./"):
        return uses[2:]
    if uses.startswith(OWN + "/"):
        return uses[len(OWN) + 1:].rsplit("@", 1)[0]
    if uses.startswith(OWN + "@"):
        return "."
    return None


def resolve_action(target):
    for name in ("action.yml", "action.yaml"):
        candidate = name if target == "." else target.rstrip("/") + "/" + name
        if candidate in ACTIONS:
            return candidate
    return None


def compatible(typ, value):
    if typ == "string":
        return isinstance(value, str)
    if typ == "boolean":
        return isinstance(value, bool)
    if typ == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    return False


def body(p):
    """Exclude input declarations when looking for references to inputs."""
    if p in WORKFLOWS:
        return {k: v for k, v in DOCS[p].items() if k not in ("on", True)}
    return {"runs": DOCS[p].get("runs"), "outputs": DOCS[p].get("outputs")}

class SchemaContracts(unittest.TestCase):
    def clean(self, errors):
        self.assertFalse(errors, "\n" + "\n".join(errors))

    def test_01_documents_are_named_mappings(self):
        self.assertTrue(WORKFLOWS)
        self.assertTrue(ACTIONS)
        errors = []
        for p, doc in DOCS.items():
            if not isinstance(doc, dict):
                errors.append(f"{p}: document must be a mapping")
            elif not nonempty(doc.get("name")):
                errors.append(f"{p}: name must be a nonempty string")
        self.clean(errors)

    def test_02_composite_actions_declare_metadata_and_shells(self):
        errors = []
        for p in ACTIONS:
            doc = DOCS[p]
            if not nonempty(doc.get("description")):
                errors.append(f"{p}: description must be a nonempty string")
            runs = doc.get("runs")
            if not isinstance(runs, dict) or runs.get("using") != "composite":
                errors.append(f"{p}: runs.using must be composite")
                continue
            steps = runs.get("steps")
            if not isinstance(steps, list) or not steps:
                errors.append(f"{p}: runs.steps must be a nonempty list")
                continue
            for i, step in enumerate(steps, 1):
                if "run" in step and not nonempty(step.get("shell")):
                    errors.append(f"{p}: step {i} must declare shell")
        self.clean(errors)

    def test_03_steps_run_or_use_exactly_one_target(self):
        errors = []
        for _, where, _, steps in groups():
            for i, step in enumerate(steps, 1):
                if not isinstance(step, dict):
                    errors.append(f"{where}: step {i} must be a mapping")
                    continue
                kinds = [k for k in ("run", "uses") if k in step]
                if len(kinds) != 1 or not nonempty(step.get(kinds[0])):
                    errors.append(f"{where}: step {i} must declare exactly one of run or uses")
                if "run" in step and "with" in step:
                    errors.append(f"{where}: step {i} combines run and with")
                if "uses" in step and "shell" in step:
                    errors.append(f"{where}: step {i} combines uses and shell")
        self.clean(errors)

    def test_04_composite_action_inputs_and_outputs(self):
        errors = []
        for p in ACTIONS:
            doc = DOCS[p]
            for name, spec in (doc.get("inputs") or {}).items():
                where = f"{p}: input {name}"
                if not isinstance(name, str) or not isinstance(spec, dict):
                    errors.append(f"{where}: invalid declaration")
                    continue
                if not nonempty(spec.get("description")):
                    errors.append(f"{where}: missing description")
                if "required" in spec and not isinstance(spec["required"], bool):
                    errors.append(f"{where}: required must be boolean")
                if "default" in spec and not isinstance(spec["default"], str):
                    errors.append(f"{where}: action defaults must be strings")
            for name, spec in (doc.get("outputs") or {}).items():
                where = f"{p}: output {name}"
                if not isinstance(spec, dict):
                    errors.append(f"{where}: invalid declaration")
                    continue
                if not nonempty(spec.get("description")) or not nonempty(spec.get("value")):
                    errors.append(f"{where}: composite output needs description and value")
        self.clean(errors)

    def test_05_reusable_workflows_are_only_callable(self):
        errors = []
        for p, doc in reusable().items():
            events = triggers(doc)
            if "workflow_call" not in events:
                errors.append(f"{p}: missing on.workflow_call")
            extra = set(events) - {"workflow_call"}
            if extra:
                errors.append(f"{p}: belongs on the caller, found triggers {sorted(extra)}")
            value = events.get("workflow_call")
            if value is not None and not isinstance(value, dict):
                errors.append(f"{p}: workflow_call must be a mapping or empty")
        self.clean(errors)

    def test_06_reusable_input_types_and_defaults(self):
        errors = []
        for p, doc in reusable().items():
            for name, spec in (call(doc).get("inputs") or {}).items():
                where = f"{p}: input {name}"
                if not isinstance(name, str) or not isinstance(spec, dict):
                    errors.append(f"{where}: invalid declaration")
                    continue
                unknown = set(spec) - {"description", "required", "default", "type"}
                if unknown:
                    errors.append(f"{where}: unknown fields {sorted(unknown)}")
                typ = spec.get("type")
                if typ not in ("string", "boolean", "number"):
                    errors.append(f"{where}: invalid type {typ!r}")
                if "required" in spec and not isinstance(spec["required"], bool):
                    errors.append(f"{where}: required must be boolean")
                if "description" in spec and not nonempty(spec["description"]):
                    errors.append(f"{where}: description must be a nonempty string")
                if "default" in spec and not compatible(typ, spec["default"]):
                    errors.append(
                        f"{where}: default {spec['default']!r} does not match type {typ!r}"
                    )
        self.clean(errors)

    def test_07_reusable_secrets_and_outputs(self):
        errors = []
        for p, doc in reusable().items():
            spec = call(doc)
            for name, secret in (spec.get("secrets") or {}).items():
                where = f"{p}: secret {name}"
                if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", str(name)):
                    errors.append(f"{where}: invalid secret name")
                if not isinstance(secret, dict):
                    errors.append(f"{where}: invalid declaration")
                    continue
                if set(secret) - {"description", "required"}:
                    errors.append(f"{where}: unknown fields {sorted(set(secret) - {'description', 'required'})}")
                if "required" in secret and not isinstance(secret["required"], bool):
                    errors.append(f"{where}: required must be boolean")

            jobs = doc.get("jobs") or {}
            for name, output in (spec.get("outputs") or {}).items():
                where = f"{p}: output {name}"
                if not isinstance(output, dict) or not nonempty(output.get("value")):
                    errors.append(f"{where}: reusable output needs a value")
                    continue
                for job_id, out_name in re.findall(
                    r"(?<![\w.-])jobs\.([\w-]+)\.outputs\.([\w-]+)", output["value"]
                ):
                    if job_id not in jobs:
                        errors.append(f"{where}: unknown job {job_id}")
                    elif out_name not in (jobs[job_id].get("outputs") or {}):
                        errors.append(f"{where}: job {job_id} does not declare output {out_name}")
        self.clean(errors)

    def test_08_permissions_are_explicit_and_valid(self):
        errors = []
        allowed = {
            "actions", "artifact-metadata", "attestations", "checks", "contents",
            "deployments", "discussions", "id-token", "issues", "models", "packages",
            "pages", "pull-requests", "repository-projects", "security-events",
            "statuses", "vulnerability-alerts",
        }

        def check(where, perms):
            if isinstance(perms, str):
                if perms not in ("read-all", "write-all"):
                    errors.append(f"{where}: invalid permissions {perms!r}")
                return
            if not isinstance(perms, dict):
                errors.append(f"{where}: permissions must be a mapping or read-all/write-all")
                return
            for scope, level in perms.items():
                if scope not in allowed:
                    errors.append(f"{where}: unknown permission scope {scope!r}")
                if level not in ("read", "write", "none"):
                    errors.append(f"{where}: invalid {scope} permission {level!r}")
                if scope == "id-token" and level == "read":
                    errors.append(f"{where}: id-token does not support read")

        for p in WORKFLOWS:
            doc = DOCS[p]
            if "permissions" in doc:
                check(p, doc["permissions"])
            elif p not in INHERITED_PERMISSIONS:
                errors.append(f"{p}: missing explicit top-level permissions")
            for jid, job in (doc.get("jobs") or {}).items():
                if "permissions" in job:
                    check(f"{p}:{jid}", job["permissions"])
        self.clean(errors)

    def test_09_jobs_and_timeouts(self):
        errors = []

        def timeout(where, item):
            if "timeout-minutes" not in item:
                return
            value = item["timeout-minutes"]
            dynamic = isinstance(value, str) and value.startswith("$" + "{{")
            if not dynamic and not (
                isinstance(value, (int, float)) and not isinstance(value, bool) and value > 0
            ):
                errors.append(f"{where}: timeout-minutes must be positive, got {value!r}")

        for p in WORKFLOWS:
            jobs = DOCS[p].get("jobs")
            if not isinstance(jobs, dict) or not jobs:
                errors.append(f"{p}: jobs must be a nonempty mapping")
                continue
            for jid, job in jobs.items():
                where = f"{p}:{jid}"
                if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]*", str(jid)):
                    errors.append(f"{where}: invalid job id")
                if not isinstance(job, dict):
                    errors.append(f"{where}: job must be a mapping")
                    continue
                runner = "runs-on" in job and isinstance(job.get("steps"), list) and bool(job["steps"])
                called = nonempty(job.get("uses"))
                if bool(runner) == bool(called):
                    errors.append(f"{where}: job must either run steps or call a reusable workflow")
                if called and ("steps" in job or "runs-on" in job):
                    errors.append(f"{where}: reusable job cannot declare steps or runs-on")
                timeout(where, job)

        for _, where, _, steps in groups():
            for i, step in enumerate(steps, 1):
                timeout(f"{where}: step {i}", step)
        self.clean(errors)

    def test_10_job_dependencies_exist_and_are_acyclic(self):
        errors = []
        for p in WORKFLOWS:
            jobs = DOCS[p].get("jobs") or {}
            graph = {}
            for jid, job in jobs.items():
                needs = job.get("needs") or []
                if isinstance(needs, str):
                    needs = [needs]
                graph[jid] = needs
                for dep in needs:
                    if dep not in jobs:
                        errors.append(f"{p}:{jid}: unknown dependency {dep}")

            visiting, visited = set(), set()

            def visit(jid):
                if jid in visiting:
                    errors.append(f"{p}: dependency cycle through {jid}")
                    return
                if jid in visited or jid not in graph:
                    return
                visiting.add(jid)
                for dep in graph[jid]:
                    visit(dep)
                visiting.remove(jid)
                visited.add(jid)

            for jid in graph:
                visit(jid)

            for jid, job in jobs.items():
                ancestors = set()
                pending = list(graph[jid])
                while pending:
                    dep = pending.pop()
                    if dep not in ancestors and dep in graph:
                        ancestors.add(dep)
                        pending.extend(graph[dep])
                for dep in context_refs(job, "needs"):
                    if dep not in ancestors:
                        errors.append(f"{p}:{jid}: reads needs.{dep} without depending on it")
        self.clean(errors)

    def test_11_step_references_point_to_earlier_steps(self):
        errors = []
        for p, where, scope, steps in groups():
            seen = set()
            all_ids = set()
            for i, step in enumerate(steps, 1):
                for ref in context_refs(step, "steps"):
                    if ref not in seen:
                        errors.append(f"{where}: step {i} references unknown or later step {ref}")
                if "id" in step:
                    sid = step["id"]
                    if not isinstance(sid, str) or not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_-]*", sid):
                        errors.append(f"{where}: step {i} has invalid id {sid!r}")
                    elif sid.lower() in all_ids:
                        errors.append(f"{where}: duplicate step id {sid}")
                    else:
                        all_ids.add(sid.lower())
                        seen.add(sid)
            outputs = scope.get("outputs") or {}
            for ref in context_refs(outputs, "steps"):
                if ref not in seen:
                    errors.append(f"{where}: outputs reference unknown step {ref}")
        self.clean(errors)

    def test_12_expressions_use_declared_inputs_and_secrets(self):
        errors = []
        for p in list(reusable()) + ACTIONS:
            doc = DOCS[p]
            declared = (doc.get("inputs") if p in ACTIONS else call(doc).get("inputs")) or {}
            declared = {name.lower() for name in declared}
            for ref in context_refs(body(p), "inputs"):
                if ref.lower() not in declared:
                    errors.append(f"{p}: undeclared input {ref}")

        for p, doc in reusable().items():
            declared = {name.upper() for name in (call(doc).get("secrets") or {})}
            declared.add("GITHUB_TOKEN")
            for ref in context_refs(body(p), "secrets"):
                if ref.upper() not in declared:
                    errors.append(f"{p}: undeclared secret {ref}")
        self.clean(errors)

    def test_13_called_workflows_match_their_interfaces(self):
        errors = []
        for p in WORKFLOWS:
            for jid, job in (DOCS[p].get("jobs") or {}).items():
                if "uses" not in job:
                    continue
                where = f"{p}:{jid}"
                target = resolve_internal(job["uses"])
                if target is None:
                    continue
                if target not in WORKFLOWS or "workflow_call" not in triggers(DOCS[target]):
                    errors.append(f"{where}: {job['uses']} is not a reusable workflow in this repo")
                    continue
                interface = call(DOCS[target])
                inputs = interface.get("inputs") or {}
                passed = job.get("with") or {}
                for name, value in passed.items():
                    if name not in inputs:
                        errors.append(f"{where}: {target} has no input {name}")
                        continue
                    if isinstance(value, str) and "$" + "{{" in value:
                        continue
                    if not compatible(inputs[name].get("type"), value):
                        errors.append(f"{where}: {name}={value!r} does not match {inputs[name].get('type')}")
                for name, spec in inputs.items():
                    if spec.get("required") and "default" not in spec and name not in passed:
                        errors.append(f"{where}: missing required input {name} for {target}")

                secrets = job.get("secrets") or {}
                if secrets == "inherit":
                    continue
                if not isinstance(secrets, dict):
                    errors.append(f"{where}: secrets must be inherit or a mapping")
                    continue
                declared = interface.get("secrets") or {}
                for name in secrets:
                    if name not in declared:
                        errors.append(f"{where}: {target} has no secret {name}")
                for name, spec in declared.items():
                    if (spec or {}).get("required") and name not in secrets:
                        errors.append(f"{where}: missing required secret {name} for {target}")
        self.clean(errors)

    def test_14_called_actions_receive_valid_inputs(self):
        # The generator checks reusable hand-written workflows. Extend the same
        # interface contract to composite actions and repository-maintenance workflows.
        errors = []
        for p, where, _, steps in groups():
            if p in WORKFLOWS and pathlib.Path(p).name.startswith("reusable-"):
                continue
            for i, step in enumerate(steps, 1):
                if "uses" not in step:
                    continue
                target = resolve_internal(step["uses"])
                if target is None:
                    continue
                action = resolve_action(target)
                if action is None:
                    errors.append(f"{where}: step {i} uses missing action {step['uses']}")
                    continue
                inputs = DOCS[action].get("inputs") or {}
                passed = step.get("with") or {}
                for name in passed:
                    if name not in inputs:
                        errors.append(f"{where}: step {i}: {action} has no input {name}")
                for name, spec in inputs.items():
                    if (spec or {}).get("required") and "default" not in (spec or {}) and name not in passed:
                        errors.append(f"{where}: step {i}: missing required input {name} for {action}")
        self.clean(errors)

    def test_15_actions_index_matches_all_composite_actions(self):
        # workflows.manifest.yml <-> reusable workflows is already checked by gen-workflows.
        rows = []
        for line in (ROOT / "docs/actions-index.md").read_text().splitlines():
            if not line.startswith("|"):
                continue
            cells = [cell.strip() for cell in line.strip().strip("|").split("|")]
            if cells[0].startswith("`"):
                self.assertEqual(len(cells), 3, f"malformed actions-index row: {line}")
                rows.append((cells[0].strip("`"), cells[1].strip("`"), cells[2]))
        self.assertTrue(rows, "docs/actions-index.md has no entries")
        errors = []
        names, paths = set(), set()
        for name, path, description in rows:
            resolved = path if path in WORKFLOWS or path in ACTIONS else resolve_action(path)
            if resolved is None:
                errors.append(f"docs/actions-index.md: {name} points to missing workflow/action {path}")
                continue
            if name in names:
                errors.append(f"docs/actions-index.md: duplicate name {name}")
            if resolved in paths:
                errors.append(f"docs/actions-index.md: duplicate path {path}")
            if not description:
                errors.append(f"docs/actions-index.md: {name} has no description")
            names.add(name)
            paths.add(resolved)
        for action in ACTIONS:
            if action not in paths:
                errors.append(f"docs/actions-index.md: missing composite action {action}")
        self.clean(errors)

    def test_16_third_party_references_are_sha_pinned_with_versions(self):
        errors = []
        checked = 0
        for p in FILES:
            for number, line in enumerate(TEXTS[p].splitlines(), 1):
                m = re.match(
                    r"""^\s*(?:-\s*)?uses:\s*(?:"([^"]+)"|'([^']+)'|([^\s#]+))\s*(?:#\s*(.*))?$""",
                    line,
                )
                if not m:
                    continue
                uses = next(v for v in m.group(1, 2, 3) if v is not None)
                comment = (m.group(4) or "").strip()
                if resolve_internal(uses) is not None:
                    continue
                checked += 1
                where = f"{p}:{number}: {uses}"
                if p == "actions/lychee-link-check/action.yml" and uses in PENDING_PINS:
                    continue
                if uses.startswith("docker://"):
                    if not re.fullmatch(r"docker://.+@sha256:[0-9a-f]{64}", uses):
                        errors.append(f"{where}: container image must be pinned to a digest")
                    continue
                if not re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+@[0-9a-f]{40}", uses):
                    errors.append(f"{where}: third-party reference must pin a full 40-character commit SHA")
                elif not re.fullmatch(r"v\d+(?:\.\d+){0,2}(?:[-+][A-Za-z0-9.-]+)?", comment):
                    errors.append(f"{where}: pinned reference needs a version comment")
        self.assertGreater(checked, 0)
        self.clean(errors)

    def test_17_all_parsed_uses_are_checked_for_pinning(self):
        # Ensure the textual version-comment check above sees every uses: value.
        errors = []
        for p in FILES:
            actual = []
            if p in WORKFLOWS:
                for job in (DOCS[p].get("jobs") or {}).values():
                    if "uses" in job:
                        actual.append(job["uses"])
                    actual.extend(s["uses"] for s in job.get("steps") or [] if "uses" in s)
            else:
                actual.extend(s["uses"] for s in DOCS[p]["runs"]["steps"] if "uses" in s)
            textual = []
            for line in TEXTS[p].splitlines():
                m = re.match(r"""^\s*(?:-\s*)?uses:\s*(?:"([^"]+)"|'([^']+)'|([^\s#]+))""", line)
                if m:
                    textual.append(next(v for v in m.group(1, 2, 3) if v is not None))
            if sorted(actual) != sorted(textual):
                errors.append(f"{p}: some uses references were not covered by the pinning check")
        self.clean(errors)


if __name__ == "__main__":
    program = unittest.main(argv=[sys.argv[0], "-v"], exit=False)
    sys.exit(0 if program.result.wasSuccessful() else 1)
PY

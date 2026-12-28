# AGENTS.md

Guidance for AI coding agents that work **in** this repository, or that **add these Actions to another repository**.

This file is optimized for LLM agents. Prefer structured sections, tables, and checklists over prose. When in doubt, copy from `examples/` and adapt inputs; do not reinvent job YAML.

## STOP — before you open a PR

**Hard gate. Do not open or leave a pull request without a changelog fragment.**

1. Add exactly one file under `.changelog/<branch-slug>.md` (see [`.changelog/README.md`](.changelog/README.md)):

   ```markdown
   semver: minor
   type: Added
   Short user-facing summary of the change.
   ```

2. **Never edit `CHANGELOG.md` by hand.** Hand-editing it skips the release PR and can auto-tag a version without the proper fragment flow. The release loop is: fragment → merge → `release-changelog-pr.yml` opens `rel/vX.Y.Z` → merge that → `tag-release.yml` tags and publishes.
3. `semver:` is required (`major` | `minor` | `patch`). There is no default. Omitting it fails CI.
4. `type:` is optional (`Added` | `Changed` | `Deprecated` | `Removed` | `Fixed` | `Security`).
5. Filename is a unique slug only. Prefer the branch name with `/` replaced by `-`.
6. Do not rely on the `skip-changelog` / `no-changelog` labels. Those are for humans on pure docs/chore PRs. Agents add a fragment by default.
7. Before `gh pr create`, confirm the fragment is staged: `git status` must show a new `.changelog/*.md` file.

CI Validate fails the PR without a well-formed fragment. A PR without one is incomplete.

## What this is

`LLazyEmail/documentation-actions` is a collection of:

1. **Composite Actions** under `actions/<name>/` (step-level reuse). Use when the caller keeps custom steps around shared logic.
2. **Reusable workflows** under `.github/workflows/reusable-*.yml` (job-level reuse via `workflow_call`). Prefer these when the entire job should move unchanged.
3. **Examples** under `examples/` showing thin caller workflows for consumer repos. Always start here.
4. **Skills** under `skills/` — reusable checklists for humans and agents.

Current pin: `LLazyEmail/documentation-actions@v1` (floating major). Draft adoption PRs may use `@main` only during the adoption window. Prefer full SHA + Renovate for production.

## Start here (decision tree)

| Goal | Start with | Notes |
| --- | --- | --- |
| Add docs CI (lint + links + build) to a Docusaurus site | `examples/docs-ci.yml` → `reusable-docs-ci.yml@v1` | Toggle booleans; keep triggers on the caller |
| PR test build only | `examples/test-deploy.yml` | Enable `pr-comment` if you want the build summary on the PR |
| Pages deploy | `examples/deploy-pages.yml` or short name `reusable-pages-deploy` | Modern Pages needs `pages: write` + `id-token: write` |
| Soft-fail link check | `examples/link-check.yml` | Soft by default; issue creation only on schedule |
| Awesome-list validators | `examples/awesome-list-checks.yml` | Scripts live here; no local copies needed |
| Changelog / docs-index / catalog commit-back | Matching `examples/*.yml` | Use `secrets: inherit` + `contents: write` |
| Auto-rebase stacked PRs | `examples/auto-rebase-prs.yml` | Schedule + workflow_dispatch |
| Star thank-you comment | `examples/star-request.yml` | `pull_request_target` |
| Stand up a whole new docs site | `skills/docusaurus-docs-site/SKILL.md` | Full checklist including Node, i18n, AGENTS.md, PR template |

Full inventory (append-only): [`docs/actions-index.md`](docs/actions-index.md).

## New guides (read these)

- [`docs/architecture.md`](docs/architecture.md) — clean layers and design principles
- [`docs/yaml-ai-rules.md`](docs/yaml-ai-rules.md) — strict YAML rules for agents
- [`docs/naming.md`](docs/naming.md) — long names + short-name aliases / v2 plan
- [`llms.txt`](llms.txt) — compact LLM entry point

## Decision rules for consumers

1. Prefer a **reusable workflow** when the whole job should move (deploy, changelog, docs-index, auto-rebase, docs-ci).
2. Prefer a **composite action** when the caller keeps custom steps around shared logic (markdownlint globs, lychee path lists, build annotations).
3. Awesome-list validators ship scripts inside this repo — consumers do not need local copies once adopted.
4. Docusaurus inputs must match the consumer: `working-directory` (`website` vs `.`), Node version, package-manager cache path, and any `prebuild-command`.
5. Never invent new job YAML from scratch. Copy an example, adjust inputs and triggers, keep permissions minimal.
6. Prefer short-name aliases (see the table in `docs/naming.md`; e.g. `reusable-pages-deploy`, `reusable-test-deploy`, `reusable-pr-report`). Both names work and take the same inputs. Aliases are generated: to add one, add an entry under `aliases:` in `workflows.manifest.yml`, then run `python3 scripts/gen-workflows.py` (it also writes the alias tables in `docs/naming.md` and `docs/deprecation.md`). Never hand-edit an alias file. New inputs go on the long workflow only; regenerate and the aliases pick them up. Every reusable workflow must be listed in the manifest (see CONTRIBUTING.md). `tests/gen-workflows.test.sh` and `tests/short-name-aliases.test.sh` fail on drift.

## Required caller setup

- Org / repo **Actions access** must allow reusable workflows from `LLazyEmail/documentation-actions`.
- Pass `secrets: inherit` on `uses:` workflow calls that need `GITHUB_TOKEN` write (changelog commit, pages deploy, star comment).
- Pin `@v1` after release. Do not leave production consumers on `@main` longer than the adoption window.
- Keep triggers, path filters, and permissions on the **caller**. The reusable workflow only contains the job body.

## Working on this repository

- Every `uses:` of a third-party Action is pinned to a full commit SHA with a `# vX.Y.Z` comment. Renovate keeps them current.
- `.github/workflows/ci.yml` lints YAML and runs unit/self-tests.
- Release loop:
  1. PRs add `.changelog/` fragments.
  2. `release-changelog-pr.yml` opens a `rel/vX.Y.Z` release PR that folds them into `CHANGELOG.md`.
  3. Merging that PR (or any push to `main` while a changelog version has no tag) runs `tag-release.yml`: creates `vX.Y.Z`, publishes a GitHub Release with those notes (idempotent if the tag already exists).
  4. `release.yml` moves the floating major tag (`v1`) when that Release is published.
- Small draft PRs; commit trailer `Co-authored-by: petroved <arthur.tkachenko.netweight@gmail.com>`.
- Do not merge or close PRs unless the human owner asks.
- Never delete curated content in sibling awesome-list repos; extend or annotate.
- When adding an action, append **exactly one new row** to [`docs/actions-index.md`](docs/actions-index.md). Do not reorder or edit other rows. Keep the action entirely under `actions/<name>/` (+ reusable workflow + example).

## Changelog entries (`.changelog/`) — REQUIRED for every PR

**AI rule: every pull request must include a changelog entry under `.changelog/`.** Do not open or leave a PR without one. CI will fail the Validate job otherwise. The hard gate at the top of this file is the same rule — both must be satisfied.

**Never edit `CHANGELOG.md` by hand.** Doing so bypasses the release PR and can cause `tag-release.yml` to publish a version without a fragment. Add one flat file under [`.changelog/`](.changelog/) instead (see [`.changelog/README.md`](.changelog/README.md)):

```markdown
semver: minor
type: Added
Short user-facing summary.
```

- `semver:` is required (`major` | `minor` | `patch`).
- `type:` is optional (`Added` | `Changed` | `Deprecated` | `Removed` | `Fixed` | `Security`).
- Filename is a unique slug only (avoids merge conflicts on `CHANGELOG.md`). Prefer the branch name with `/` replaced by `-`.
- CI validates entries on every PR. The `skip-changelog` / `no-changelog` labels exist for pure docs-only or chore-only PRs, but agents should still add an entry by default rather than relying on the label.
- After merge, **Changelog release PR** folds waiting entries into `CHANGELOG.md` and opens `rel/vX.Y.Z`. Merge that release PR; **Tag release** creates the git tag + GitHub Release automatically, and `release.yml` moves floating `v1`.

## Common pitfalls (for agents)

| Pitfall | Fix |
| --- | --- |
| Leaving production on `@main` | Switch to `@v1` (or SHA) after the first release lands |
| Missing `secrets: inherit` on commit-back workflows | Required for changelog, docs-index, catalog-api, star-request |
| Wrong `working-directory` / lockfile path | Match the consumer layout (`website/` vs root) |
| Hard-failing lychee on flaky external links | Keep soft-fail (default); only create issues on schedule |
| Mass-reformat in an adoption PR | Land a dedicated reformat PR after maintainer OK |
| Editing `CHANGELOG.md` by hand | Use `.changelog/` fragments only |
| Opening a PR without a `.changelog/` entry | Always add one; CI Validate fails without it |
| Reordering `docs/actions-index.md` | Append-only — stacked PRs will conflict |
| Forgetting path filters on callers | Keep triggers + path filters on the consumer workflow |
| Using long workflow names when a short alias exists | Prefer the short name from `docs/naming.md` (e.g. `reusable-pages-deploy`, `reusable-test-deploy`) |

## Reference

- Architecture: [`docs/architecture.md`](docs/architecture.md)
- YAML AI rules: [`docs/yaml-ai-rules.md`](docs/yaml-ai-rules.md)
- Naming: [`docs/naming.md`](docs/naming.md)
- Action inventory: [`docs/actions-index.md`](docs/actions-index.md)
- Examples: [`examples/`](examples/)
- Adoption notes: [`docs/adoption.md`](docs/adoption.md)
- Design conventions: [`docs/design.md`](docs/design.md)
- Full AI agent guide: [`docs/ai-agent-guide.md`](docs/ai-agent-guide.md)
- Docusaurus site checklist skill: [`skills/docusaurus-docs-site/SKILL.md`](skills/docusaurus-docs-site/SKILL.md)
- Release notes: `CHANGELOG.md` (compiled from `.changelog/` entries)

## Append-only actions index

When adding an action, append **one new row** to [`docs/actions-index.md`](docs/actions-index.md). Do not reorder, edit, or delete existing rows. Keep the action entirely under `actions/<name>/` (plus its reusable workflow and example). Do not rewrite the root README table in action PRs.

## PR hygiene (all LLazyEmail repos)

Full checklist: [`skills/pr-hygiene/SKILL.md`](skills/pr-hygiene/SKILL.md). Consumer template: [`docs/templates/AGENTS.md`](docs/templates/AGENTS.md).

1. **Same file → same PR.** Edits to the same file go in one PR; do not open a second PR touching a file another open PR edits.
2. **`Merge after #X`.** A PR that depends on another starts its body with `Merge after #X`.
3. **`Closes #N`.** A combined PR lists every PR it replaces as `Closes #N`, so GitHub closes them on merge. Note: GitHub only auto-closes *issues* this way. Also add a `Supersedes #N` line for replaced PRs so [`close-superseded`](docs/actions/close-superseded.md) closes them.
4. **Grouped dependency updates.** Use weekly grouped Dependabot ([`examples/dependabot.yml`](examples/dependabot.yml)) or Renovate.
5. **AI fixes only on failure.** See [`docs/ai-fix-step.md`](docs/ai-fix-step.md) (design note).

## Rebase requests

When a rebase is requested, first dispatch the shared rebase workflow with the
target `pr-numbers`. Only fall back to a manual rebase if the workflow cannot
resolve the conflicts, with the owner's approval for any history replacement.
Do not dispatch an untargeted bulk workflow for a targeted request.

### Contributor (fork) PRs that conflict or can't be pushed to

Never force-push (or push at all) to a contributor's fork. Instead:

1. Create `supersede/pr-<N>` in the base repo from `main`, cherry-pick the
   contributor's commits (keep their authorship) and resolve the conflict so both
   `main`'s content and the contribution survive (for awesome lists, also mirror
   the entry on the matching docs page).
2. Credit the contributor with `Co-authored-by: <login> <<id>+<login>@users.noreply.github.com>`.
3. Open a draft PR whose body **starts with `Supersedes #N`** and links the original.
   Comment on #N with a link to the new PR. Do not close #N.
4. When the new PR merges, [`close-superseded`](docs/actions/close-superseded.md)
   closes #N with a thank-you comment. `Closes #N` does not close PRs.

Repositories that opt in to `supersede-fork-prs: true` get steps 1–3 from the
auto-rebase workflow; do them by hand only when the workflow reports a conflict
that needs a person.

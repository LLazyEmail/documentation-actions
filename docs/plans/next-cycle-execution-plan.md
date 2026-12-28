# Next-cycle execution plan

Snapshot: 2026-12-29 (Europe/Kiev), `main` at [`788fc99`](https://github.com/LLazyEmail/documentation-actions/commit/788fc9918b5a285df1e71ac93cc9f75e8f703b84).
This is a proposal for Arthur to approve. Each roadmap item below is intended as a separate draft PR.

## 1. Current state snapshot

### Branch, tags, and releases

- The default branch is `main`. Its latest commit is the merge of release PR #228.
- Latest release: [v2.21.1](https://github.com/LLazyEmail/documentation-actions/releases/tag/v2.21.1), published 2026-12-29 00:06 (Europe/Kiev). The floating `v2` tag and `v2.21.1` both point to `788fc99`.
- `v1` is frozen at `v1.18.1` (`1e453ce`). The repository has 73 tags and 71 GitHub Releases.
- `.changelog/` contains only its README, so there are no unreleased changelog fragments.
- **Per-release pinning is not active.** The [v2.21.1 Tag release run](https://github.com/LLazyEmail/documentation-actions/actions/runs/52395612113) warned that `RELEASE_PIN_TOKEN` is not set. Its dry run counted 22 internal references in 15 files that would have been pinned. Those 22 references remain at `@main` in `v2`, so a caller pinned to `@v2` or `@v2.21.1` still runs the current action code from `main`.

### Reusable workflows and short aliases

- `.github/workflows/` has 42 files: 35 `reusable-*.yml` workflows and 7 workflows for this repository itself (CI, self-tests, changelog validation, three release workflows, and a local auto-rebase job).
- `workflows.manifest.yml` lists all 35 reusable workflows: 13 generated short aliases and 22 checked workflows. `scripts/gen-workflows.py` generates the aliases and their tables in [docs/naming.md](../naming.md) and [docs/deprecation.md](../deprecation.md). Nine single-action wrappers also get their input declarations and action `with:` lines generated from the corresponding `action.yml`.
- There are 13 composite actions under `actions/`, plus the umbrella root `action.yml`, and 26 caller examples under `examples/`.
- `reusable-docs-suite.yml` is the umbrella entry point for new Docusaurus sites. Its optional Pages deploy, README sync, and conflict labeling jobs default to `false`.

| Short alias | Long name |
| --- | --- |
| `reusable-pages-deploy` | `reusable-docusaurus-pages-deploy` |
| `reusable-test-deploy` | `reusable-docusaurus-test-deploy` |
| `reusable-readme-sync` | `reusable-readme-docs-sync-check` |
| `reusable-readme-only` | `reusable-comment-readme-only` |
| `reusable-label-conflicts` | `reusable-label-conflicted-prs` |
| `reusable-pr-report` | `reusable-pr-status-report` |
| `reusable-thin-content` | `reusable-thin-content-check` |
| `reusable-image-check` | `reusable-build-image-check` |
| `reusable-entry-format` | `reusable-awesome-entry-format-check` |
| `reusable-npm-check` | `reusable-npm-script-check` |
| `reusable-auto-rebase` | `reusable-auto-rebase-prs` |
| `reusable-close-superseded` | `reusable-close-superseded-prs` |
| `reusable-awesome-checks` | `reusable-awesome-list-checks` |

All file names above are under `.github/workflows/` and end in `.yml`. Long names remain supported for all of v2, with no removal date ([decision in #181](https://github.com/LLazyEmail/documentation-actions/issues/181)).

### CI and tests

- `ci.yml` runs on pull requests and pushes to `main`: yamllint 1.38.0, actionlint 1.7.12, and `bash tests/run-unit.sh` on Node 26.
- `tests/run-unit.sh` runs 22 `tests/*.test.sh` and 15 `tests/*.test.js` files. `tests/gen-workflows.test.sh` and `tests/short-name-aliases.test.sh` catch generator and alias drift.
- `self-test.yml` runs the same unit tests on pull requests that change `actions/`, `fixtures/`, `tests/`, or that workflow itself.
- `validate-changelog-entries.yml` requires a changelog fragment on pull requests unless the PR has the `no-changelog`, `skip-changelog`, or `dependencies` label.
- There is no `package.json`. Local commands are listed in [CONTRIBUTING.md](../../CONTRIBUTING.md#local-checks). `.github/CODEOWNERS` assigns `@atherdon` to the whole repository.
- The latest CI run on `main` passed.

### Open pull requests and issues

There were **0 open pull requests** before this plan. The only other remote branches, `docs/require-changelog-fragments` and `rel/v2.21.1`, contain no commits that are missing from `main`.

| Open issue | State and remaining work |
| --- | --- |
| [#203](https://github.com/LLazyEmail/documentation-actions/issues/203) | Proposal to move the `atherdon/fuck-ecoflow` i18n sync script and `uk-docs-links` plugin here. The issue says nothing is to be implemented yet and leaves open how to distribute the link plugin. |
| [#181](https://github.com/LLazyEmail/documentation-actions/issues/181) | Reorganization around a single source of truth and per-release pinning. All five decisions were answered on 2026-11-23. The manifest, generator, and optional pinning exist; enabling pinning and moving the five inline workflows remain. |
| [#47](https://github.com/LLazyEmail/documentation-actions/issues/47) | Docs-site skill: validate `skills/docusaurus-docs-site/SKILL.md` on a consumer, write a tutorial, choose a publication venue, and add a starter template. A comment lists gaps found while building `LLazyEmail/v-school`. |
| [#16](https://github.com/LLazyEmail/documentation-actions/issues/16) | Renovate Dependency Dashboard. Three `actions/cache` updates are awaiting schedule: pinning to `0057852`, updating to v4.3.0, and updating to v6. |

### Documentation drift noticed

- `README.md` pins `@v2` at the top, but its Quick start example uses `reusable-docs-ci.yml@v1`. `AGENTS.md` and `docs/architecture.md` also still recommend `@v1` in several places, as do multiple files in `examples/`.
- `README.md` describes `docs/reorganization-proposal.md` as a draft with nothing decided, while that document records the 2026-11-23 decisions.
- [docs/plans/auto-rebase-separate-repository.md](auto-rebase-separate-repository.md) is still marked as a draft plan and proposes a repository named `LLazyEmail/auto-rebase`. The extraction has since happened in `LLazyEmail/pr-rebase`.
- `MERGE_ORDER.md` dates from 2026-10-30 and still has unchecked items for cutting `v1`.
- The manifest header says CI runs `python3 scripts/gen-workflows.py --check`; `ci.yml` runs this check indirectly through `tests/gen-workflows.test.sh`.

## 2. Open PR merge order and overlap audit

| PR | CI status | Mergeability | Files changed | Overlap |
| --- | --- | --- | --- | --- |
| None | No open PRs to check | Not applicable | None | None |

- The GitHub CLI listing and the REST API both returned zero open pull requests at the time of this snapshot.
- This plan adds only `docs/plans/next-cycle-execution-plan.md`, which no other open PR modifies.
- **Recommended order:** merge this plan PR first once approved and CI-green, then execute the roadmap in section 3 in the listed order.
- Before opening each future PR, recheck open PRs. Several roadmap items touch `README.md`, `AGENTS.md`, `workflows.manifest.yml`, and `docs/actions-index.md`. Keep only one PR touching a given file open at a time, and start any dependent PR body with `Merge after #X`.
- Renovate updates from #16 should be reviewed when they open, separately from the roadmap.

## 3. Architecture and release roadmap

### Compatibility rules for every PR

1. New behavior is **opt-in and off by default**. A caller that does not set the new input keeps its current behavior. Do not rename or remove inputs or workflow names during v2.
2. Declare new inputs on the long workflow or in the manifest and regenerate aliases with `python3 scripts/gen-workflows.py`. Never hand-edit generated alias files.
3. Add tests for both the default (unchanged) behavior and the enabled behavior. Add a self-test for every new action, and append exactly one row to `docs/actions-index.md`.
4. Keep existing documentation in place and extend or annotate it. Keep long names and the existing auto-rebase workflows available.
5. Add one `.changelog/` fragment per user-facing PR; do not hand-edit `CHANGELOG.md`.
6. Note for future changes: v2.20.0 enabled the lychee `cache` input by default. Future behavior changes should follow the off-by-default rule above.

### Auto-rebase split between repositories

The following default-branch callers were checked for this snapshot:

| Consumer | Auto-rebase caller |
| --- | --- |
| `LLazyEmail/awesome-email-marketing`, `awesome-newsletters`, `markdown-regex`, `_trying_simple_tags`, `v-school` | `LLazyEmail/pr-rebase/.github/workflows/reusable-auto-rebase.yml@v1` |
| `LLazyEmail/template-runtime-display` | `LLazyEmail/pr-rebase/.github/workflows/reusable-auto-rebase.yml` pinned to commit `d21107a` (`v1.0.0`) |
| `LLazyEmail/assemblya`, `LLazyEmail/fuck-ecoflow` | `LLazyEmail/pr-rebase/.github/workflows/reusable-auto-rebase-prs.yml@v1` |
| `LLazyEmail/content-marketing` | `LLazyEmail/pr-rebase/actions/auto-rebase@v1` (composite action) |
| `atherdon/fuck-ecoflow`, `atherdon/assemblya` | `LLazyEmail/documentation-actions/.github/workflows/reusable-auto-rebase.yml@v2` |

- New LLazyEmail auto-rebase callers should use `LLazyEmail/pr-rebase/.github/workflows/reusable-auto-rebase.yml`, pinned by commit SHA where the repository's rules require it.
- `LLazyEmail/awesome-email-marketing` also calls `LLazyEmail/pr-rebase` for closing superseded PRs, while its documentation checks still use `documentation-actions`.
- The two `atherdon` forks remain supported callers of `documentation-actions@v2`. Do not remove or rewrite those workflows, and do not migrate the forks without Arthur's approval.
- On the default branches of both repositories, `actions/auto-rebase/action.yml`, `rebase.js`, and `supersede.js`, and `actions/close-superseded/action.yml` and `close.js`, are currently identical.
- This repository's own `.github/workflows/auto-rebase-prs.yml` is a separate inline job. It runs every six hours and updates PRs whose merge state is `behind`, `dirty`, or `unknown`. The shared action also handles `unstable` and `blocked` PRs that are behind, while leaving `clean` PRs alone ([docs/auto-rebase.md](../auto-rebase.md)).

### Release process

The current loop already follows `LLazyEmail/generate-template`:

| Step | `LLazyEmail/generate-template` | `LLazyEmail/documentation-actions` |
| --- | --- | --- |
| Record a change | Changesets | `.changelog/` fragments |
| Prepare a version | `changesets.yml` opens a "Version packages" PR | `release-changelog-pr.yml` opens a `rel/vX.Y.Z` PR |
| Publish when the version PR merges | `changesets/action` runs `npx changeset publish` and creates a GitHub Release | `tag-release.yml` creates the tag and GitHub Release and moves the floating major tag |
| Additional publishing | `npm-publish.yml` publishes to GitHub Packages on a published release | `release.yml` moves the major tag for releases that emit a `release` event; optional per-release pinning runs inside `tag-release.yml` |

Keep this model. For an Actions repository, publishing means the tag and GitHub Release; no npm publication is needed unless the i18n plugin in #203 becomes an npm package. The version PR remains the review point before a release.

### Ordered PRs

| Order | Proposed PR | Scope and acceptance criteria |
| --- | --- | --- |
| 1 | Document the auto-rebase split and refresh version guidance | Add a dated note to `README.md`, `AGENTS.md`, `docs/auto-rebase.md`, `docs/deprecation.md`, and [the earlier extraction plan](auto-rebase-separate-repository.md) describing the split above. Annotate the outdated `@v1` guidance with `@v2`, and update the README description of the reorganization proposal and `MERGE_ORDER.md`. Documentation only; no caller changes. |
| 2 | Harden the release workflow | Keep the fragment → release PR → tag loop modeled on `generate-template`. Add an opt-in, off-by-default release gate that runs lint and unit tests before `tag-release.yml` creates a tag; currently `tag-release.yml` and `ci.yml` start independently on pushes to `main`. Extend `tests/tag-release.test.sh`. Document the change in [docs/pinning.md](../pinning.md) and `CONTRIBUTING.md`. |
| 3 | Verify per-release pinning on the next release | If Arthur enables `RELEASE_PIN_TOKEN` (Contents and Workflows write on this repository), check the next release: the tag should point to a pinning commit whose internal references use that release tag, and `v2` should point to the same commit. Do not retag existing releases. Record the result as a documentation update. |
| 4 | Add a compatibility and cross-repository drift check | Add a test that compares the public inputs, secrets, and defaults of reusable workflows against the latest `v2` release and fails on removed or renamed inputs or changed defaults. Separately, add an opt-in, off-by-default workflow that reports differences between this repository's auto-rebase files and `LLazyEmail/pr-rebase`, without changing either copy. Split into two PRs if the files differ. |
| 5 | Move inline workflows into composite actions | The five workflows listed in [docs/reorganization-proposal.md](../reorganization-proposal.md) still contain inline logic: `comment-readme-only`, `label-conflicted-prs`, `pr-status-report`, `readme-docs-sync-check`, and `awesome-entry-format-check`. Move one workflow per PR, keeping workflow names, inputs, defaults, and outputs. Regenerate aliases and add self-tests. |
| 6 | Switch this repository's own auto-rebase job to `pr-rebase` | Replace the inline job in `.github/workflows/auto-rebase-prs.yml` with a caller of `LLazyEmail/pr-rebase/.github/workflows/reusable-auto-rebase.yml`, keeping the existing schedule. This brings the shared handling of `unstable` and `blocked` PRs to this repository. Leave the published reusable auto-rebase workflows in place for the `atherdon` forks. |
| 7 | Add an optional i18n check (#203) | Add a new composite action and reusable workflow for i18n checks, defaulting to read-only `check` mode, with `write` mode only when explicitly selected. Generalize the locale beyond `uk`. Leave the Docusaurus link plugin in `atherdon/fuck-ecoflow` until its distribution is decided. Consumers adopt it in separate PRs after release. |
| 8 | Validate the docs-site skill (#47) | Follow `skills/docusaurus-docs-site/SKILL.md` on one consumer, record gaps, and fix the skill in one PR, including the remaining items from the #47 comment. Write the tutorial and any starter template in later, separate PRs. |

After each group of merged PRs, review and merge the generated release PR only when its CI is green. Then confirm that the new tag, GitHub Release, and floating `v2` tag agree. Any future umbrella workflow remains an additional opt-in entry point and does not replace existing names.

## 4. Open decisions for Arthur

1. **Approve the sequence?** Execute the roadmap in section 3 in the listed order, one draft PR at a time for overlapping files.
2. **Enable per-release pinning?** Configure `RELEASE_PIN_TOKEN` so the next release pins internal action references to its own tag.
3. **Keep the fork compatibility path?** Keep the existing `documentation-actions` auto-rebase workflows for `atherdon/fuck-ecoflow` and `atherdon/assemblya`, with no removal date, while new LLazyEmail callers use `LLazyEmail/pr-rebase`.
4. **Switch this repository's own auto-rebase job?** Replace the inline `.github/workflows/auto-rebase-prs.yml` job with the `LLazyEmail/pr-rebase` reusable workflow.
5. **Start the i18n work?** Add the optional i18n check from #203 this cycle, leaving the link plugin in `atherdon/fuck-ecoflow` for now.

---
name: changelog-patterns
description: Guide for agents on changelog fragments, release PRs, and commit-back workflows in documentation-actions and consumers. Required reading before opening any PR in this repository.
---

# Changelog patterns

## Hard rule (this repository)

**Every PR must include a `.changelog/` fragment. Never hand-edit `CHANGELOG.md`.**

- Add one file: `.changelog/<branch-slug>.md` (slug = branch name with `/` → `-`).
- Header is required. No default for `semver:`.

```markdown
semver: minor
type: Added
Short user-facing summary of the change.
```

- `semver:` is required: `major` | `minor` | `patch`.
- `type:` is optional: `Added` | `Changed` | `Deprecated` | `Removed` | `Fixed` | `Security`.
- Do not use the `skip-changelog` / `no-changelog` labels as an agent. Those are for humans on pure docs/chore. Agents add a fragment by default.
- Before `gh pr create`, confirm `git status` shows the new `.changelog/*.md` file. A PR without it is incomplete; CI Validate fails.

## Why not edit CHANGELOG.md

Hand-editing `CHANGELOG.md` skips the release PR. `tag-release.yml` tags whatever version heading is newest on `main`, so a hand-edited section can publish a release without the fragment flow. The correct loop is:

1. PR adds `.changelog/` fragment.
2. Merge to `main`.
3. `release-changelog-pr.yml` opens (or refreshes) `rel/vX.Y.Z` that folds fragments into `CHANGELOG.md`.
4. Merge that release PR.
5. `tag-release.yml` creates the tag and GitHub Release. `release.yml` moves the floating major tag.

## In consumer repos

- Prefer `reusable-changelog.yml` for regenerating from git history.
- Pass `commit-paths` and use `secrets: inherit` + `contents: write`.
- Keep commit messages consistent.

## Quick fragment

```bash
slug=$(git branch --show-current | tr '/' '-')
cat > ".changelog/${slug}.md" <<'ENTRY'
semver: minor
type: Added
Short user-facing summary of the change.
ENTRY
```

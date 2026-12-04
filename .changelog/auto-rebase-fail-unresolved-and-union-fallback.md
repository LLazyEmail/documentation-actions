semver: minor
type: Changed
auto-rebase: two gaps found via awesome-email-marketing#488 (4 Dec 2026). A dispatch with `rebase-conflicts: true` tried a rebase and a merge-fallback, both stopped on an addition-only list conflict, and the run stayed green because the caller had `fail-on-conflict: false`. `fail-on-skipped-conflicts: true` now also turns the run red in that situation (the PR still has an open conflict). It stays off by default; callers that only set `fail-on-conflict: false` are unchanged.

Also: when `union-merge-paths` is empty, `supersede-union-paths` is reused for same-repo sweeps, rebase-conflicts and merge-fallback. A supersede PR that later conflicts in the same list files can keep both sides, instead of stopping with "Needs a person".

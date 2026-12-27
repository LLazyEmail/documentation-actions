semver: patch
type: Changed
Auto-rebase conflict reports now explain when a file matches `supersede-union-paths` but the conflict is not pure addition-only (content or both-added), so the union resolver is skipped. Suggests manual resolution or the squash option.

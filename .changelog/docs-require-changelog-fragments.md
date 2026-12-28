semver: patch
type: Changed
Agent guidance now requires a `.changelog/` fragment on every PR and forbids hand-editing `CHANGELOG.md`, so releases always go through the fragment → release PR → tag loop.

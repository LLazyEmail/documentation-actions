#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
script="$root/actions/lychee-link-check/build-args.sh"
test -x "$script"

# New inputs exist on both the action and the reusable workflow.
grep -q "docusaurus-root:" "$root/actions/lychee-link-check/action.yml"
grep -q "config-file:" "$root/actions/lychee-link-check/action.yml"
grep -q "cache:" "$root/actions/lychee-link-check/action.yml"
grep -q "max-cache-age:" "$root/actions/lychee-link-check/action.yml"
grep -q "docusaurus-root:" "$root/.github/workflows/reusable-link-check.yml"
grep -q "config-file:" "$root/.github/workflows/reusable-link-check.yml"
grep -q "cache:" "$root/.github/workflows/reusable-link-check.yml"
grep -q "max-cache-age:" "$root/.github/workflows/reusable-link-check.yml"
# docusaurus-root / config-file defaults stay empty so existing callers keep today's args unchanged.
awk '/^  docusaurus-root:/{f=1} f&&/default:/{print; exit}' \
  "$root/actions/lychee-link-check/action.yml" | grep -q "''"
awk '/^  config-file:/{f=1} f&&/default:/{print; exit}' \
  "$root/actions/lychee-link-check/action.yml" | grep -q "''"
awk '/^      docusaurus-root:/{f=1} f&&/default:/{print; exit}' \
  "$root/.github/workflows/reusable-link-check.yml" | grep -q "''"
awk '/^      config-file:/{f=1} f&&/default:/{print; exit}' \
  "$root/.github/workflows/reusable-link-check.yml" | grep -q "''"
# cache defaults to true so consecutive runs are fast with no caller change.
awk '/^  cache:/{f=1} f&&/default:/{print; exit}' \
  "$root/actions/lychee-link-check/action.yml" | grep -q "'true'"
awk '/^      cache:/{f=1} f&&/default:/{print; exit}' \
  "$root/.github/workflows/reusable-link-check.yml" | grep -q "true"
echo "lychee docusaurus-root/config-file/cache inputs: ok"

run_build() {
  BASE_ARGS="$1" CONFIG_FILE="${2-}" DOCUSAURUS_ROOT="${3-}" \
    CACHE="${CACHE-true}" MAX_CACHE_AGE="${MAX_CACHE_AGE-1d}" \
    GITHUB_WORKSPACE="${GITHUB_WORKSPACE-/workspace}" \
    "$script" 2>"$tmp/err"
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# Pass-through when both inputs are empty (including whitespace-only) and cache is off.
out="$(CACHE=false run_build $'--verbose\nREADME.md' '' '')"
[[ "$out" == $'--verbose\nREADME.md' ]] || { echo "pass-through failed: '$out'"; exit 1; }
out="$(CACHE=false run_build $'--verbose\nREADME.md' '  ' $'\n')"
[[ "$out" == $'--verbose\nREADME.md' ]] || { echo "whitespace inputs should be ignored: '$out'"; exit 1; }
echo "lychee build-args pass-through: ok"

# --config is prepended only when the file exists.
cfg="$tmp/.lychee.toml"
touch "$cfg"
out="$(CACHE=false run_build $'README.md' "$cfg" '')"
[[ "$out" == $'--config '"$cfg"$' \nREADME.md' ]] || { echo "config exists failed: '$out'"; exit 1; }
[[ ! -s "$tmp/err" ]] || { echo "unexpected stderr: $(cat "$tmp/err")"; exit 1; }

out="$(CACHE=false run_build $'README.md' "$tmp/missing.toml" '')"
[[ "$out" == $'README.md' ]] || { echo "missing config should not add --config: '$out'"; exit 1; }
grep -q "skipping --config" "$tmp/err" || { echo "missing config should warn"; exit 1; }
echo "lychee build-args config-file: ok"

# Docusaurus flags use the expanded workspace path and the flags that aem #427 proved work.
export GITHUB_WORKSPACE="/home/runner/work/repo/repo"
out="$(CACHE=false run_build $'--verbose\nREADME.md' '' 'website')"
expected=$'--root-dir /home/runner/work/repo/repo/website --fallback-extensions md,mdx --index-files index.md,index.mdx,. \n--verbose\nREADME.md'
[[ "$out" == "$expected" ]] || { echo "docusaurus-root failed: '$out'"; exit 1; }

# Leading/trailing slashes on the relative root are stripped.
out="$(CACHE=false run_build $'README.md' '' '/website/')"
printf '%s\n' "$out" | grep -Fq -- "--root-dir /home/runner/work/repo/repo/website " \
  || { echo "slash stripping failed: '$out'"; exit 1; }

# Both inputs together: --config then Docusaurus flags, then caller args.
out="$(CACHE=false run_build $'README.md' "$cfg" 'website')"
printf '%s\n' "$out" | grep -Fq -- "--config $cfg " || { echo "combined missing --config: '$out'"; exit 1; }
printf '%s\n' "$out" | grep -Fq -- "--root-dir /home/runner/work/repo/repo/website " \
  || { echo "combined missing --root-dir: '$out'"; exit 1; }
printf '%s\n' "$out" | grep -Fq "README.md" || { echo "combined dropped BASE_ARGS: '$out'"; exit 1; }
echo "lychee build-args docusaurus-root: ok"

# Cache flags are appended by default, and skipped when already present or disabled.
out="$(CACHE=true MAX_CACHE_AGE=1d run_build $'--verbose\nREADME.md' '' '')"
printf '%s\n' "$out" | grep -Fq -- "--cache --max-cache-age 1d " \
  || { echo "default cache flags missing: '$out'"; exit 1; }
printf '%s\n' "$out" | grep -Fq "README.md" || { echo "cache run dropped BASE_ARGS: '$out'"; exit 1; }

out="$(CACHE=true MAX_CACHE_AGE=2d run_build $'--verbose\nREADME.md' '' '')"
printf '%s\n' "$out" | grep -Fq -- "--max-cache-age 2d " \
  || { echo "custom max-cache-age missing: '$out'"; exit 1; }

out="$(CACHE=false run_build $'README.md' '' '')"
printf '%s\n' "$out" | grep -q -- '--cache' && { echo "cache=false should not add --cache: '$out'"; exit 1; }
[[ "$out" == $'README.md' ]] || { echo "cache=false should pass through: '$out'"; exit 1; }

out="$(CACHE=true run_build $'--cache --verbose\nREADME.md' '' '')"
# Already has --cache: do not double-append.
count="$(printf '%s' "$out" | grep -o -- '--cache' | wc -l)"
[[ "$count" -eq 1 ]] || { echo "should not double-append --cache: '$out' (count=$count)"; exit 1; }
echo "lychee build-args cache: ok"



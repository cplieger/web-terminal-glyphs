#!/usr/bin/env bash
# The version each commit shape publishes: cplieger/ci's git-cliff-version
# script reads the committed cliff.toml over a one-commit fixture history, and
# scripts/release.sh turns its outputs into the version. It needs git-cliff,
# which the CI scripts job lacks, so publish.yaml runs it before the release.
# Usage: levels_test.sh <path to the action's compute.sh>
#
# SC2015: `cond && ok || no` cannot mis-fire, because lib.sh's ok/no/skip return 0
# unconditionally by design.
# shellcheck disable=SC2015
set -u

# shellcheck source-path=SCRIPTDIR
. "$(dirname -- "$0")/../shell/lib.sh"
new_workdir >/dev/null

COMPUTE="${1:-}"
CLIFF="${CLIFF:-$REPO_ROOT/cliff.toml}"
RELEASE="$REPO_ROOT/scripts/release.sh"

fatal() {
  no "precondition" "$1"
  report
  exit 1
}

[ -s "$COMPUTE" ] || fatal "no compute.sh at '${COMPUTE}'"
command -v git-cliff >/dev/null || fatal "git-cliff is not on PATH"

mkdir -p "$WORK/dist" "$WORK/old" "$WORK/bin"
for f in WebTerminalGlyphs.woff2 cell.json LICENSE NOTICE; do
  echo new >"$WORK/dist/$f"
  echo old >"$WORK/old/$f"
done
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
[ "${1:-} ${2:-}" = "release download" ] || exit 97
while [ $# -gt 0 ]; do
  [ "$1" = --dir ] && cp "$GH_ASSETS"/* "${2:?}"/
  shift
done
EOF
chmod +x "$WORK/bin/gh" || fatal "gh stub"

# publishes <name> <tag or -> <file>... -- <message> <next>: one commit over
# a feat on glyphs/a.py, tagged <tag> unless it is -.
publishes() {
  local name="$1" tag="$2" d out next
  shift 2
  local -a files=()
  while [ "$1" != -- ]; do
    files+=("$1")
    shift
  done
  local msg="$2" want="$3"
  d="$WORK/$name"
  g() { git -C "$d" -c user.name=t -c user.email=t@t -c commit.gpgsign=false -c tag.gpgsign=false "$@"; }
  git init -q -b main "$d" && mkdir -p "$d/glyphs" && echo a >"$d/glyphs/a.py" \
    && g add -A && g commit -qm 'feat: initial' || fatal "$name: fixture"
  [ "$tag" = - ] || g tag "$tag" || fatal "$name: tag"
  for f in "${files[@]}"; do
    mkdir -p "$d/$(dirname "$f")" && echo b >>"$d/$f" || fatal "$name: $f"
  done
  g add -A && g commit -qm "$msg" || fatal "$name: commit"
  out="$WORK/$name.out"
  (cd "$d" && CHANNEL=stable REPO_TYPE=none GIT_CLIFF_CONFIG="$CLIFF" GITHUB_OUTPUT="$out" \
    bash "$COMPUTE" >"$WORK/$name.log" 2>&1) || fatal "$name: compute.sh failed: $(cat "$WORK/$name.log")"
  next="$(cd "$d" && env PATH="$WORK/bin:$PATH" GH_ASSETS="$WORK/old" DIST="$WORK/dist" DRY_RUN=1 \
    LATEST="$(sed -n 's/^latest=//p' "$out")" BASE="$(sed -n 's/^base=//p' "$out")" \
    CHANGE_LEVEL="$(sed -n 's/^change_level=//p' "$out")" bash "$RELEASE" 2>&1 \
    | sed -n 's/^release: .* -> \(v[^ ]*\) .*/\1/p')"
  [ "$next" = "$want" ] && ok "$name publishes $want" \
    || no "$name publishes $want" "got '${next}', change level $(sed -n 's/^change_level=//p' "$out")"
}

publishes fix v1.2.3 glyphs/a.py -- 'fix: x' v1.2.4
publishes feat v1.2.3 glyphs/a.py -- 'feat(box): x' v1.3.0
publishes feat-bang v1.2.3 glyphs/a.py -- 'feat!: x' v2.0.0
publishes footer v1.2.3 glyphs/a.py -- $'fix: x\n\nBREAKING CHANGE: y' v2.0.0
publishes chore-deps-bang v1.2.3 glyphs/a.py -- 'chore(deps)!: x' v2.0.0
publishes chore-deps v1.2.3 glyphs/a.py -- 'chore(deps): x' v1.2.4
publishes unconventional v1.2.3 glyphs/a.py -- 'tweak things' v1.2.4
publishes feat-mixed v1.2.3 glyphs/a.py README.md -- 'feat: x' v1.3.0
publishes feat-tests v1.2.3 tests/t.py -- 'feat: x' v1.3.0
# A commit touching only excluded files raises nothing: the changed assets still
# ship as the patch.
publishes feat-bang-markdown v1.2.3 docs/how.md -- 'feat!: x' v1.2.4
publishes footer-markdown v1.2.3 README.md -- $'fix: x\n\nBREAKING CHANGE: y' v1.2.4
publishes feat-renovate v1.2.3 renovate.json -- 'feat: x' v1.2.4
# Conventional commits types are case-insensitive and BREAKING-CHANGE is a
# synonym of the footer.
publishes upper-feat v1.2.3 glyphs/a.py -- 'Feat: x' v1.3.0
publishes hyphen-footer v1.2.3 glyphs/a.py -- $'fix: x\n\nBREAKING-CHANGE: y' v2.0.0
publishes no-tag - glyphs/a.py -- 'feat!: x' v1.0.0

report

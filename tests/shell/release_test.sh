#!/usr/bin/env bash
# scripts/release.sh run whole under DRY_RUN=1 in a fixture repo with gh
# stubbed: the next version from LATEST, BASE and CHANGE_LEVEL, the asset gate,
# the notes, and the refusals. Then the excluded-file list, which cliff.toml,
# release.sh and publish.yaml each spell in their own syntax.
#
# SC2015: `cond && ok || no` cannot mis-fire, because lib.sh's ok/no/skip return 0
# unconditionally by design.
# shellcheck disable=SC2015
set -u

# shellcheck source-path=SCRIPTDIR
. "$(dirname -- "$0")/lib.sh"
new_workdir >/dev/null

RELEASE="${RELEASE:-$REPO_ROOT/scripts/release.sh}"
ASSETS=(WebTerminalGlyphs.woff2 cell.json LICENSE NOTICE)

fatal() {
  no "precondition" "$1"
  report
  exit 1
}

[ -s "$RELEASE" ] || fatal "no $RELEASE"

# Fixture history: v1.2.3 and v3.9.4 on the first commit, then a shipped fix,
# then a Markdown-only commit; v5.0.0 sits on the fix.
FIX="$WORK/repo"
g() { git -C "$FIX" -c user.name=t -c user.email=t@t -c commit.gpgsign=false -c tag.gpgsign=false "$@"; }
git init -q -b main "$FIX" || fatal "git init"
mkdir -p "$FIX/glyphs"
echo a >"$FIX/glyphs/a.py"
g add -A && g commit -qm 'feat: initial' && g tag v1.2.3 && g tag v3.9.4 || fatal "first commit"
echo b >>"$FIX/glyphs/a.py"
g add -A && g commit -qm 'fix: shipped change' && g tag v5.0.0 || fatal "fix commit"
echo b >"$FIX/README.md"
g add -A && g commit -qm 'docs: readme only' || fatal "readme commit"

# dist holds this build's assets; old the latest release's, all different;
# onechanged differs only in cell.json; short lacks NOTICE.
mkdir -p "$WORK/dist" "$WORK/old" "$WORK/onechanged" "$WORK/short" "$WORK/bin"
for f in "${ASSETS[@]}"; do
  echo new >"$WORK/dist/$f"
  echo old >"$WORK/old/$f"
  echo new >"$WORK/onechanged/$f"
  [ "$f" = NOTICE ] || echo new >"$WORK/short/$f"
done
echo old >"$WORK/onechanged/cell.json"

# The gh stub serves GH_ASSETS as the latest release's assets and refuses every
# other call; each argv is logged.
cat >"$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$GH_LOG"
[ "${1:-} ${2:-}" = "release download" ] || {
  echo "gh stub: refused $*" >&2
  exit 97
}
dir=""
while [ $# -gt 0 ]; do
  [ "$1" = --dir ] && dir="${2:-}"
  shift
done
[ -n "$dir" ] || exit 98
cp "$GH_ASSETS"/* "$dir"/
EOF
chmod +x "$WORK/bin/gh" || fatal "gh stub"

DIST_DIR="$WORK/dist"
# run_release <assets gh serves> <LATEST> <BASE> <CHANGE_LEVEL>: sets OUT and RC.
run_release() {
  : >"$WORK/gh.log"
  OUT="$(cd "$FIX" && env PATH="$WORK/bin:$PATH" GH_LOG="$WORK/gh.log" GH_ASSETS="$1" \
    GITHUB_REPOSITORY=cplieger/web-terminal-glyphs DIST="$DIST_DIR" DRY_RUN=1 \
    LATEST="$2" BASE="$3" CHANGE_LEVEL="$4" bash "$RELEASE" 2>&1)"
  RC=$?
}

# expect_next <LATEST> <BASE> <CHANGE_LEVEL> <next>
expect_next() {
  local want="release: ${1:-<none>} -> $4 (change level $3)"
  run_release "$WORK/old" "$1" "$2" "$3"
  [ "$RC" = 0 ] && grep -Fxq -- "$want" <<<"$OUT" \
    && ok "LATEST=${1:-<empty>} BASE=$2 $3 publishes $4" \
    || no "LATEST=${1:-<empty>} BASE=$2 $3 publishes $4" "rc=$RC: $OUT"
}

expect_next v1.2.3 v1.2.4 major v2.0.0
expect_next v1.2.3 v1.2.4 minor v1.3.0
expect_next v1.2.3 v1.2.4 patch v1.2.4
expect_next v1.2.3 v1.2.4 none v1.2.4
expect_next v3.9.4 v3.9.5 major v4.0.0
expect_next v3.9.4 v3.9.5 minor v3.10.0
# The action's BASE on a run at a tagged commit is that tag.
expect_next v1.2.3 v1.2.3 none v1.2.3
# No tag yet: BASE is the first version whatever the level.
expect_next "" v1.0.0 major v1.0.0
expect_next "" v1.0.0 minor v1.0.0
[ ! -s "$WORK/gh.log" ] && ok "no tag: gh is not called" || no "no tag: gh is not called" "$(cat "$WORK/gh.log")"

run_release "$WORK/old" v1.2.3 v1.2.4 patch
pattern="release download v1\.2\.3 --repo cplieger/web-terminal-glyphs --dir [^ ]+"
for f in "${ASSETS[@]}"; do pattern+=" --pattern=${f//./\\.}"; done
grep -Eqx -- "$pattern" "$WORK/gh.log" && [ "$(wc -l <"$WORK/gh.log")" -eq 1 ] \
  && ok "gh downloads the four assets of LATEST once" \
  || no "gh downloads the four assets of LATEST once" "$(cat "$WORK/gh.log")"
grep -Fxq "release: changed since v1.2.3: WebTerminalGlyphs.woff2 cell.json LICENSE NOTICE" <<<"$OUT" \
  && ok "all four changed assets are named" || no "all four changed assets are named" "$OUT"
grep -Fxq '## v1.2.4' <<<"$OUT" && grep -Fxq -- '- fix: shipped change' <<<"$OUT" \
  && ok "notes list the shipped commit under the version" || no "notes list the shipped commit under the version" "$OUT"
! grep -Fq 'docs: readme only' <<<"$OUT" && ! grep -Fq 'feat: initial' <<<"$OUT" \
  && ok "notes leave out the Markdown-only commit and commits before LATEST" \
  || no "notes leave out the Markdown-only commit and commits before LATEST" "$OUT"

run_release "$WORK/old" v5.0.0 v5.0.1 none
grep -Fxq -- '- rebuilt assets: WebTerminalGlyphs.woff2 cell.json LICENSE NOTICE' <<<"$OUT" \
  && ok "with no shipped commit the notes name the rebuilt assets" \
  || no "with no shipped commit the notes name the rebuilt assets" "rc=$RC: $OUT"

run_release "$WORK/onechanged" v1.2.3 v1.2.4 patch
grep -Fxq "release: changed since v1.2.3: cell.json" <<<"$OUT" && grep -Fq ' -> v1.2.4 ' <<<"$OUT" \
  && ok "one changed asset is named alone and still cuts" || no "one changed asset is named alone and still cuts" "$OUT"

run_release "$WORK/dist" v1.2.3 v1.2.4 major
[ "$RC" = 0 ] && grep -Fxq "release: assets match v1.2.3; nothing to cut" <<<"$OUT" && ! grep -Fq ' -> ' <<<"$OUT" \
  && ok "identical assets cut nothing whatever the level" || no "identical assets cut nothing whatever the level" "rc=$RC: $OUT"

# An action output that is missing reaches the step as an empty string.
run_release "$WORK/old" v1.2.3 "" major
[ "$RC" != 0 ] && grep -q 'BASE' <<<"$OUT" && ! grep -Fq ' -> ' <<<"$OUT" \
  && ok "an empty BASE is refused" || no "an empty BASE is refused" "rc=$RC: $OUT"
run_release "$WORK/old" v1.2.3 v1.2.4 ""
[ "$RC" != 0 ] && grep -q 'CHANGE_LEVEL' <<<"$OUT" && ! grep -Fq ' -> ' <<<"$OUT" \
  && ok "an empty CHANGE_LEVEL is refused" || no "an empty CHANGE_LEVEL is refused" "rc=$RC: $OUT"

DIST_DIR="$WORK/short"
run_release "$WORK/old" v1.2.3 v1.2.4 patch
[ "$RC" = 1 ] && grep -Fxq "release: $WORK/short/NOTICE missing or empty" <<<"$OUT" && [ ! -s "$WORK/gh.log" ] \
  && ok "a missing asset fails before gh is called" || no "a missing asset fails before gh is called" "rc=$RC: $OUT"
DIST_DIR="$WORK/dist"

# The three excluded-file lists, read from the files at run time. Each tool
# spells "a Markdown file in any directory" its own way.
read_lists() {
  python3 - "$REPO_ROOT" "$RELEASE" <<'PY'
import pathlib, re, sys, tomllib
import yaml
root = pathlib.Path(sys.argv[1])
md = {"**/*.md", "*.md", "**.md"}
def norm(xs):
    return " ".join(sorted("*.md" if x in md else x for x in xs))
cliff = tomllib.loads((root / "cliff.toml").read_text())["git"]["exclude_paths"]
wf = yaml.safe_load((root / ".github/workflows/publish.yaml").read_text())
on = wf.get("on", wf.get(True))  # PyYAML reads the bare key on as True
ignore = on["push"]["paths-ignore"]
line = next(l for l in pathlib.Path(sys.argv[2]).read_text().splitlines() if l.startswith("subjects="))
spec = re.findall(r"':!([^']+)'", line)
print("cliff.toml", norm(cliff))
print("publish.yaml", norm(ignore))
print("release.sh", norm(spec))
PY
}
lists="$(read_lists)" || fatal "reading the excluded-file lists: $lists"
[ "$(wc -l <<<"$lists")" -eq 3 ] || fatal "expected three lists: $lists"
cliff_list="$(sed -n 's/^cliff\.toml //p' <<<"$lists")"
[ -n "$cliff_list" ] && [ "$(cut -d' ' -f2- <<<"$lists" | sort -u | wc -l)" -eq 1 ] \
  && ok "cliff.toml, publish.yaml and release.sh exclude the same files ($cliff_list)" \
  || no "cliff.toml, publish.yaml and release.sh exclude the same files" "$lists"

report

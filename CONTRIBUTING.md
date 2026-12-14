# Contributing to web-terminal-glyphs

The [shared rules](https://github.com/cplieger/.github/blob/main/CONTRIBUTING.md) for commits, releases, synced files, checks and review apply here, except where the release facts below differ from them.

## Rules

- A Monaspace version bump re-measures the companion with fontTools and lands in one commit. That commit updates the version and digests in `scripts/fetch-companion.sh`, `SOURCE` in `glyphs/companion.py`, the measured constants in `glyphs/cell.py`, the shade dots in `glyphs/families/shade.py` and the companion literals in the geometry tests.
- The geometry tests compare the font with those literals and never open the companion file. A bump that skips the measurements passes them, and the font keeps the old face's strokes, shade dots and line metrics.
- A change to the glyph tables or to `LEFT_TO_COMPANION` in `glyphs/companion.py` updates the codepoint counts in `README.md` and `docs/how-it-works.md`. No check derives them from the code, so a green build leaves both pages stale.

## Checks

Pull request CI builds no font and runs neither test tier. Both tiers run only in the Publish workflow, after the merge, so run the README's [Building](README.md#building) commands before you push.

Rebuild with `uv run scripts/build.py` after each change to `glyphs/` or `scripts/build.py`. Both test tiers test the font already in `dist/` and build one only when it is missing, so a stale build passes.

## Releases

A push publishes a new font release only when the built `WebTerminalGlyphs.woff2`, `cell.json`, `LICENSE` or `NOTICE` differ from the latest release's files. A change to `tests/`, `.github/` or a lock file publishes nothing unless it changes one of those four files, whatever its type.

When the files differ, the commit types since the last release set the version, read by cplieger/ci's `git-cliff-version` action under this repository's `cliff.toml`. A commit that changes only Markdown, `.editorconfig`, `.gitattributes`, `.gitignore` or `renovate.json` counts toward no version. A `!` after any type, or a `BREAKING CHANGE:` or `BREAKING-CHANGE:` footer, is a major release. A `feat` is a minor release. Types are read in any case, so `Feat:` is a minor release too. Anything else is a patch.

Pull request CI runs `tests/shell/`, which checks how `scripts/release.sh` turns the action's outputs into a version. `tests/release/levels_test.sh` checks the version each commit shape publishes under `cliff.toml`. It needs git-cliff, so it runs in the Publish workflow before the release step; run it locally with `bash tests/release/levels_test.sh <path to the action's compute.sh>` after changing `cliff.toml`.

The release notes here list commit subjects as written, whatever their type, and never print a `BREAKING CHANGE:` footer. A breaking change states what a consumer must change in its subject.

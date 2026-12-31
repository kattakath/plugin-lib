# plugin-lib

Shared code vendored into kattakath Claude Code plugins

A plugin installs as its own subtree and cannot import a sibling's file. These files therefore
ship as byte-identical copies inside each plugin that uses them. This repo is their one source.
kattakath/skills pins it as the `plugin-lib` flake input: `nix run .#sync-plugin-lib` copies the
files in, and `checks.plugin-lib-parity` fails on any drift.

| File | Vendored into (kattakath/skills `plugins/<p>/`) |
|---|---|
| `lib/config.js` | opera-bookmarks, opera-pinboards, torrent-ops |
| `scripts/shell-split.js` | opera-bookmarks, opera-pinboards, torrent-ops |
| `scripts/settings-doc.js` | opera-bookmarks, opera-pinboards, torrent-ops (requires `../lib/config.js`) |
| `hooks/shellseg.py` | apify-harness, scrape-harness |

`packages.<system>.default` is a store tree of exactly these 4 files at these paths.
`checks.<system>.tests` runs `tests/` on nixpkgs `nodejs_22` and `python3 -I hooks/shellseg.py`
(the parser's self-test).

**A parser change (`shell-split.js`, `shellseg.py`) is a guard change in every plugin that
vendors it:** its bump in skills never self-lands, it goes to review.

## Provenance

Copied from kattakath/skills at origin/main `293571ece71fd4e5b81bd118e11c6801312ddbae`:

- `lib/config.js`, `scripts/shell-split.js`, `scripts/settings-doc.js` from
  `plugins/opera-bookmarks/` (identical in `plugins/opera-pinboards/` and `plugins/torrent-ops/`).
- `hooks/shellseg.py` from `plugins/apify-harness/hooks/` (identical in
  `plugins/scrape-harness/hooks/`).
- One deliberate change: the header comment that named skills' retired copy-parity script now
  names `kattakath/plugin-lib` and `plugin-lib-parity`. No code line differs.
- `tests/shell-split.test.mjs`: Bash rows of
  `plugins/opera-bookmarks/tests/fixtures/guard-cases.tsv` whose verdict turns on the
  splitter's structure, rewritten as assertions on its Segment output. Its header lists the
  rows left out and why.

## Development

`nix develop` enters the dev shell (direnv loads it from `.envrc` automatically).
`nix flake check` runs every check, including the drift checks on the files repo-kit
generates (`nix run .#write-files` rewrites them).

## License

See [LICENSE](LICENSE).

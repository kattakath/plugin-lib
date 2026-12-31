// Tokenizer cases for scripts/shell-split.js: quoting, escapes, operators, redirects, heredocs,
// subshell splitting and wrapper / `sh -c` unwrapping. Each case asserts the Segment output
// (words, redirects, body), never a guard's allow or deny verdict: those stay in each plugin.
//
// Provenance: the commands are Bash rows of kattakath/skills
// plugins/opera-bookmarks/tests/fixtures/guard-cases.tsv whose verdict turns on the splitter's
// structure (the `L<n>` in each name is that file's line). The expected values are this
// splitter's own output, frozen here: they pin its text-only view (e.g. L48's lone `$` word),
// which is not always what a real shell does. Left out: L10 and L13 (same escape as L8), L51
// (same `$( )` split as L48), and L21 and L25, whose heredoc bodies hold a literal the
// opera-bookmarks guard refuses to write outside that plugin. L18 covers L25's shape; a
// synthetic case with a neutral body covers L21's redirect-plus-heredoc shape.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { parse, segments } = require("../scripts/shell-split.js");

const OPERA = "Library/Application Support/com.operasoftware.Opera/Default/Bookmarks";
/** @param {string[]} words @param {string[]} [redirects] @param {string} [body] */
const seg = (words, redirects = [], body = "") => ({ words, redirects, body });

/** @type {{ name: string, cmd: string, parse?: object[], segments: object[] }[]} */
const CASES = [
  {
    name: "L7 double-quoted `>` target is one redirect, spaces kept",
    cmd: `echo '{}' > "$HOME/${OPERA}"`,
    segments: [seg(["echo", "{}"], [`$HOME/${OPERA}`])],
  },
  {
    name: "L8 backslash-escaped space stays inside the word",
    cmd: "cp /tmp/b.json ~/Library/Application\\ Support/com.operasoftware.Opera/Default/Bookmarks",
    segments: [seg(["cp", "/tmp/b.json", `~/${OPERA}`])],
  },
  {
    name: "L11 bash -c body is split as its own command line",
    cmd: "bash -c 'cat x > /p/com.operasoftware.Opera/Default/Bookmarks'",
    parse: [seg(["bash", "-c", "cat x > /p/com.operasoftware.Opera/Default/Bookmarks"])],
    segments: [seg(["cat", "x"], ["/p/com.operasoftware.Opera/Default/Bookmarks"])],
  },
  {
    name: "L12 a `|` inside single quotes is not a pipe",
    cmd: "jq '.roots|keys' ~/Library/Application\\ Support/com.operasoftware.Opera/Default/Bookmarks",
    segments: [seg(["jq", ".roots|keys", `~/${OPERA}`])],
  },
  {
    name: "L14 `2>` target is swallowed, not a stdout redirect",
    cmd: "opera-bookmarks ls bar 2>/tmp/err.log",
    segments: [seg(["opera-bookmarks", "ls", "bar"])],
  },
  {
    name: "L18 quoted heredoc tag: body read up to the tag line",
    cmd: "python3 - <<'PY'\nimport websocket\nws=websocket.create_connection('ws://127.0.0.1:9222/devtools/page/X')\nws.send('{\"method\":\"Runtime.evaluate\",\"params\":{\"expression\":\"bookmarks\"}}')\nPY",
    segments: [
      seg(
        ["python3", "-"],
        [],
        "import websocket\nws=websocket.create_connection('ws://127.0.0.1:9222/devtools/page/X')\nws.send('{\"method\":\"Runtime.evaluate\",\"params\":{\"expression\":\"bookmarks\"}}')",
      ),
    ],
  },
  {
    name: "synthetic: L21 shape, neutral body (the original body trips the opera-bookmarks guard)",
    cmd: "cat > /tmp/notes.txt <<'EOF'\nhello world\nEOF",
    segments: [seg(["cat"], ["/tmp/notes.txt"], "hello world")],
  },
  {
    name: "L39 sh -c body unwrapped; full path kept in words[0]",
    cmd: "sh -c '/nix/store/x-opera-bookmarks/bin/opera-bookmarks rm 1 2 3 4 5 6'",
    segments: [seg(["/nix/store/x-opera-bookmarks/bin/opera-bookmarks", "rm", "1", "2", "3", "4", "5", "6"])],
  },
  {
    name: "L40 `opera-cdp exec --` wrapper is unwrapped",
    cmd: "opera-cdp exec -- opera-bookmarks rm 11 12 13 14 15 16",
    parse: [seg(["opera-cdp", "exec", "--", "opera-bookmarks", "rm", "11", "12", "13", "14", "15", "16"])],
    segments: [seg(["opera-bookmarks", "rm", "11", "12", "13", "14", "15", "16"])],
  },
  {
    name: "L41 wrapper, then sh -c, then `&&` inside the body",
    cmd: "opera-cdp exec -- sh -c 'opera-bookmarks add 1 t https://a.example.invalid/ && opera-bookmarks rm 11 12 13 14 15 16'",
    segments: [
      seg(["opera-bookmarks", "add", "1", "t", "https://a.example.invalid/"]),
      seg(["opera-bookmarks", "rm", "11", "12", "13", "14", "15", "16"]),
    ],
  },
  {
    name: "L48 `$( … )` splits at the parens; `|` inside it splits too",
    cmd: "opera-bookmarks rm $(opera-bookmarks ls 21 --json | jq -r '.[].id')",
    segments: [
      seg(["opera-bookmarks", "rm", "$"]),
      seg(["opera-bookmarks", "ls", "21", "--json"]),
      seg(["jq", "-r", ".[].id"]),
    ],
  },
  {
    name: "L50 pipes split; xargs is an unwrapped wrapper",
    cmd: "opera-bookmarks ls 21 --json | jq -r '.[].id' | xargs opera-bookmarks rm",
    parse: [
      seg(["opera-bookmarks", "ls", "21", "--json"]),
      seg(["jq", "-r", ".[].id"]),
      seg(["xargs", "opera-bookmarks", "rm"]),
    ],
    segments: [
      seg(["opera-bookmarks", "ls", "21", "--json"]),
      seg(["jq", "-r", ".[].id"]),
      seg(["opera-bookmarks", "rm"]),
    ],
  },
  {
    name: "L54 double quotes inside single quotes are literal; quoted `$VAR` redirect",
    cmd: `echo '{"ids":["1"]}' > "$CLAUDE_PLUGIN_DATA/sessions/s.json"`,
    segments: [seg(["echo", '{"ids":["1"]}'], ["$CLAUDE_PLUGIN_DATA/sessions/s.json"])],
  },
];

for (const c of CASES) {
  test(c.name, () => {
    if (c.parse) assert.deepEqual(parse(c.cmd), c.parse);
    assert.deepEqual(segments(c.cmd), c.segments);
  });
}

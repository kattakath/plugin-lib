{
  # REQUIRED before first use: the `throw`s below and this description. Each throw
  # stops evaluation with its message, so a forgotten field can never generate (and
  # drift-check green) a LICENSE for a placeholder holder. kattakath/.github's
  # scripts/new-repo.sh fills every one of them.
  description = "Shared code vendored into kattakath Claude Code plugins";

  inputs = {
    repo-kit.url = "github:ismailkattakath/repo-kit";
    # One nixpkgs and one flake-parts for the whole fleet: follow the kit's.
    nixpkgs.follows = "repo-kit/nixpkgs";
    flake-parts.follows = "repo-kit/flake-parts";
  };

  outputs =
    inputs@{ flake-parts, repo-kit, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [ repo-kit.flakeModules.default ];

      repoKit = {
        name = "plugin-lib";
        license = {
          spdx = "MIT";
          year = "2026";
          holder = "Ismail Kattakath";
        };
        # .github/dependabot.yml is on by default; add ecosystems or directories through
        # repoKit.dependabot's other options BEFORE `nix run .#write-files`.
        gitignore.enable = true;
        # .claude/settings.json with the fleet's attribution block; add keys via claude.settings.
        claude.enable = true;
        # The repo-shape check: CLAUDE.md, the attribution block, LICENSE, the shared CI jobs
        # in .github/workflows, and kattakath/.github pins no more than one release behind.
        shape.enable = true;
        # The thin callers stay as `init` copied them: permissions, triggers, guards and secrets
        # match repo-kit's template; pins, comments and per-repo inputs may differ.
        shape.callers = [
          "arm-dependabot.yml"
          "status-labels.yml"
          "update-flake-lock.yml"
        ];
      };

      perSystem =
        { pkgs, lib, ... }:
        let
          # The vendored files, at the paths every consumer plugin keeps them at (settings-doc.js
          # requires ../lib/config.js, so the tree layout is part of the interface).
          shared = [
            ./lib/config.js
            ./scripts/shell-split.js
            ./scripts/settings-doc.js
            ./hooks/shellseg.py
          ];
          tree = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions shared;
          };
          testTree = lib.fileset.toSource {
            root = ./.;
            fileset = lib.fileset.unions (shared ++ [ ./tests ]);
          };
        in
        {
          repoKit = {
            devPackages = [
              pkgs.git
              pkgs.nodejs_22
              pkgs.python3
            ];
            requiredBins = [
              "git"
              "node"
              "python3"
            ];
          };

          # Exactly the 4 shared files; kattakath/skills' plugin-lib-parity cmp's each plugin's
          # copy against this tree, and its sync-plugin-lib app copies from it.
          packages.default = pkgs.runCommand "plugin-lib" { } "cp -r ${tree} $out";

          # The splitter's tokenizer cases and shellseg.py's own self-test (it runs as
          # `python3 -I hooks/shellseg.py`, exactly as skills' validate.yml ran it before).
          # Node 22's --test takes files, not a bare directory (`node --test tests/` fails with
          # MODULE_NOT_FOUND), and a glob matching nothing exits 0: so the shell expands the files
          # and an empty match fails the check instead of passing it vacuously.
          checks.tests =
            pkgs.runCommand "plugin-lib-tests"
              {
                nativeBuildInputs = [
                  pkgs.nodejs_22
                  pkgs.python3
                ];
              }
              ''
                cd ${testTree}
                set -- tests/*.test.mjs
                [ -e "$1" ] || { echo "no tests/*.test.mjs" >&2; exit 1; }
                node --test "$@"
                python3 -I hooks/shellseg.py
                touch $out
              '';
        };
    };
}

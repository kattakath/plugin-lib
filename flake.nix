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

      # The plugin checks a marketplace repo runs in its sandbox (kattakath/skills' originals,
      # moved here as their one home): `lib.pluginChecks { inherit pkgs; root = ./.; }` is an attrset
      # of derivations to merge into a consumer's `checks`. `root` holds
      # .claude-plugin/marketplace.json and plugins/*/. The checks needing git history or the
      # claude CLI (version-bump, validate --strict) run in CI through packages.plugin-checks.
      # scripts/plugin-checks/ is outside `shared`, so no consumer vendors or parity-checks it.
      flake.lib.pluginChecks =
        { pkgs, root }:
        let
          run =
            name: script:
            pkgs.runCommandLocal "plugin-${name}" { nativeBuildInputs = [ pkgs.python3 ]; } ''
              python3 -I ${./scripts/plugin-checks}/${script} --root ${root}
              touch $out
            '';
        in
        {
          plugin-shape = run "shape" "check-plugin-shape.py";
          plugin-deps = run "deps" "check-deps.py";
        };

      perSystem =
        {
          pkgs,
          lib,
          self',
          ...
        }:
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
          fixtureChecks =
            name:
            inputs.self.lib.pluginChecks {
              inherit pkgs;
              root = ./tests/plugin-checks + "/${name}";
            };
          good = fixtureChecks "good";
          mustFail =
            drv: want:
            pkgs.runCommandLocal "${drv.name}-must-fail" { } ''
              grep -F ${lib.escapeShellArg want} ${pkgs.testers.testBuildFailure drv}/testBuildFailure.log
              touch $out
            '';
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

          # `plugin-checks <shape|deps|version-bump> [args]`: one entry for CI steps, e.g.
          # `nix run github:kattakath/plugin-lib#plugin-checks -- version-bump --root . origin/main`.
          packages.plugin-checks = pkgs.writeShellApplication {
            name = "plugin-checks";
            runtimeInputs = [
              pkgs.python3
              pkgs.git
            ];
            text = ''
              case "''${1:-}" in
                shape) f=check-plugin-shape.py ;;
                deps) f=check-deps.py ;;
                version-bump) f=check-version-bump.py ;;
                *)
                  echo "usage: plugin-checks <shape|deps|version-bump> [args]" >&2
                  exit 2
                  ;;
              esac
              shift
              exec python3 -I ${./scripts/plugin-checks}/"$f" "$@"
            '';
          };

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

          # The three scripts' own self-tests, then lib.pluginChecks on the fixture marketplaces
          # in tests/plugin-checks: `good` passes both; `bad-deps` (b 1.1.9 against a's ^1.2.0) and
          # `bad-shape` (a 160-byte agent description) must FAIL, with the check's own message.
          checks.plugin-checks-self-tests =
            pkgs.runCommandLocal "plugin-checks-self-tests"
              {
                nativeBuildInputs = [
                  pkgs.python3
                  pkgs.git
                ];
              }
              ''
                export HOME=$TMPDIR
                for f in ${./scripts/plugin-checks}/*.py; do python3 -I "$f" --self-test; done
                touch $out
              '';

          checks.plugin-checks-good-shape = good.plugin-shape;
          checks.plugin-checks-good-deps = good.plugin-deps;
          checks.plugin-checks-bad-deps = mustFail (fixtureChecks "bad-deps").plugin-deps "a: needs b ^1.2.0, but this commit has b 1.1.9";
          checks.plugin-checks-bad-shape = mustFail (fixtureChecks "bad-shape").plugin-shape "agent-description-150b";
          # A wrong root must never pass vacuously: a marketplace with no plugins, and a root one
          # level too deep (a consumer passing ./plugins).
          checks.plugin-checks-empty-deps = mustFail (fixtureChecks "empty").plugin-deps "nothing to check";
          checks.plugin-checks-empty-shape = mustFail (fixtureChecks "empty").plugin-shape "nothing to check";
          checks.plugin-checks-deep-root-deps =
            mustFail
              (inputs.self.lib.pluginChecks {
                inherit pkgs;
                root = ./tests/plugin-checks/good/plugins;
              }).plugin-deps
              "not a marketplace root";
          checks.plugin-checks-cli = pkgs.runCommandLocal "plugin-checks-cli" { } ''
            ${lib.getExe self'.packages.plugin-checks} deps --root ${./tests/plugin-checks/good}
            if ${lib.getExe self'.packages.plugin-checks} nope 2>/dev/null; then exit 1; fi
            if ${lib.getExe self'.packages.plugin-checks} deps 2>/dev/null; then exit 1; fi
            if ${lib.getExe self'.packages.plugin-checks} shape 2>/dev/null; then exit 1; fi
            touch $out
          '';
        };
    };
}

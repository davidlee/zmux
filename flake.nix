{
  description = "zmux: a zmx with opinions — the wrapper and its argv tests";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    devshell.url = "github:numtide/devshell";
  };

  outputs = inputs @ {flake-parts, ...}: let
    # The delivery mechanism (DEC-006): the wrapper *is* the package, so an
    # overlay makes every caller conform without knowing it. The binary it
    # shadows keeps its own name, unforked and upgradeable — that is the escape
    # hatch that makes shadowing a convention rather than a trap.
    overlay = final: prev: {
      zmx-unwrapped = prev.zmx;
      zmx = final.callPackage ./pkgs/zmx {zmx = final.zmx-unwrapped;};
      zmx-new = final.callPackage ./pkgs/zmx-new {};
      zmx-state = final.callPackage ./pkgs/zmx-state {};
      zp = final.callPackage ./pkgs/zp {};
    };
  in
    flake-parts.lib.mkFlake {inherit inputs;} {
      imports = [
        inputs.devshell.flakeModule
      ];

      flake.overlays.default = overlay;

      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];

      perSystem = {system, ...}: let
        pkgs = import inputs.nixpkgs {
          inherit system;
          overlays = [overlay];
        };

        inherit (pkgs) lib;
        # -- Customise these for the project --

        # The producer contract with ~/flakes/dev-envs: every jail, form and
        # shell there is built from `dev-tools`, this flake's only tie to them.
        devToolPkgs = with pkgs; [
          # Through the overlay, so this is the wrapper: anything that calls
          # `zmx` here — a test, zp, pi-zmx — gets labels and a scope.
          zmx
          just
          shellcheck
          # The wrapper's argv tests are shell; these are what they call.
          bash
          coreutils
          findutils
          diffutils
          gnused
          # The launcher's tests take a flock.
          util-linux
          # Gives the launcher's and the Codex hook's tests a terminal.
          expect
          # Tells the launcher's tests which clients still run.
          unixtools.ps
          # Gives the launcher's tests repositories and worktrees to name.
          git
          # The harness hooks' tests run on node's own runner.
          nodejs
        ];

        devTools = pkgs.buildEnv {
          name = "zmux-dev-tools";
          paths = devToolPkgs;
        };

        # -- The package --
        #
        # The wrapper, not a build: this repo ships a shell script installed as
        # `zmx` (ADR-003). It arrives through the overlay above, so
        # `pkgs.zmx` is the wrapper and `pkgs.zmx-unwrapped` the binary.

        # The argv tests and the lint, as `nix flake check` sees them. The
        # wrapper under test is substituted by the harness itself, so these run
        # with no real zmx and no systemd (CON-004).
        wrapperSrc = lib.fileset.toSource {
          root = ./.;
          fileset = lib.fileset.unions [
            ./pkgs/zmx
            ./pkgs/zmx-new
            ./tests
          ];
        };

        wrapperTests =
          pkgs.runCommand "zmx-wrapper-tests" {
            nativeBuildInputs = with pkgs; [
              bash
              coreutils
              findutils
              diffutils
              gnused
              # The launcher's tests, which also take a flock: the lock that
              # serialises --detach and --close.
              util-linux
              expect
              unixtools.ps
              # The launcher's worktree cases build fixture repositories.
              git
            ];
          } ''
            cp -r ${wrapperSrc} source
            bash source/tests/run-tests.sh > "$out"
          '';

        harnessTests =
          pkgs.runCommand "zmx-harness-tests" {
            # `jq` reads orrery's windows for `zmx-state --sweep`.
            nativeBuildInputs = [pkgs.nodejs pkgs.expect pkgs.jq] ++ lib.optional pkgs.stdenv.hostPlatform.isDarwin pkgs.lsof;
          } ''
            cp -r ${./harness} harness
            mkdir -p tests pkgs
            cp -r ${./pkgs/zmx-state} pkgs/zmx-state
            cp ${./tests/zmx-state.test.ts} tests/zmx-state.test.ts
            cp ${./tests/zmx-state-command.test.ts} tests/zmx-state-command.test.ts
            cp ${./tests/hook-fixture.ts} tests/hook-fixture.ts
            cp ${./tests/on-a-tty.exp} tests/on-a-tty.exp
            cp ${./tests/claude-state.test.ts} tests/claude-state.test.ts
            cp ${./tests/codex-state.test.ts} tests/codex-state.test.ts
            node --test tests/zmx-state.test.ts tests/zmx-state-command.test.ts tests/claude-state.test.ts tests/codex-state.test.ts > "$out"
          '';

        wrapperLint =
          pkgs.runCommand "zmx-wrapper-lint" {
            nativeBuildInputs = [pkgs.shellcheck];
          } ''
            shellcheck ${./pkgs/zmx/wrapper.sh} ${./pkgs/zmx-new/zmx-new.sh} \
              ${./pkgs/zmx-state/zmx-state.sh} \
              ${./tests/run-tests.sh} ${./tests/stubs/zmx} \
              ${./tests/stubs/systemd-run} ${./tests/stubs/harness} \
              ${./harness/claude/zmx-state.sh} ${./harness/codex/zmx-state.sh} \
              ${./harness/advertise.sh}
            touch "$out"
          '';

        # Shadowing must cost a caller nothing but the rewrites: whatever the
        # unwrapped package ships, the wrapper ships too.
        wrapperParity = pkgs.runCommand "zmx-wrapper-parity" {} ''
          cd ${pkgs.zmx-unwrapped}
          find share -type f,l | while read -r file; do
            test -e "${pkgs.zmx}/$file" || {
              echo "missing from the wrapper: $file" >&2
              exit 1
            }
          done
          grep -q '^REAL_ZMX=.${pkgs.zmx-unwrapped}/bin/zmx.$' ${pkgs.zmx}/bin/zmx
          test "${pkgs.zmx.version}" = "${pkgs.zmx-unwrapped.version}"
          touch "$out"
        '';

        # zp creates sessions by calling `zmx`, so it only inherits the convention
        # if the `zmx` it finds is the wrapper.
        zpUsesWrapper = pkgs.runCommand "zp-uses-wrapper" {} ''
          ${pkgs.zp}/bin/zp --help > /dev/null
          grep -qF '${pkgs.zmx}/bin' ${pkgs.zp}/bin/zp
          touch "$out"
        '';

        # The launcher's sessions only conform through the wrapper.
        zmxNewUsesWrapper = pkgs.runCommand "zmx-new-uses-wrapper" {} ''
          grep -q '^ZMX=.${pkgs.zmx}/bin/zmx.$' ${pkgs.zmx-new}/bin/zmx-new
          touch "$out"
        '';

        # A jail's tools are dev-tools, so pi-zmx only finds `zmx` in a jail if
        # dev-tools carries it, and only conforms if that `zmx` is the wrapper.
        devToolsShipWrapper = pkgs.runCommand "dev-tools-ship-wrapper" {} ''
          cmp ${devTools}/bin/zmx ${pkgs.zmx}/bin/zmx
          touch "$out"
        '';
      in {
        _module.args.pkgs = pkgs;

        packages = {
          inherit (pkgs) zmx zmx-new zmx-state zp;
          default = pkgs.zmx;
          dev-tools = devTools;
        };

        # `nix flake check` builds the package and runs the wrapper's tests on
        # every declared system.
        checks = {
          inherit (pkgs) zmx;
          wrapper-tests = wrapperTests;
          wrapper-lint = wrapperLint;
          wrapper-parity = wrapperParity;
          harness-tests = harnessTests;
          zp-uses-wrapper = zpUsesWrapper;
          zmx-new-uses-wrapper = zmxNewUsesWrapper;
          dev-tools-ship-wrapper = devToolsShipWrapper;
        };

        devshells.default.packages = devToolPkgs;
      };
    };
}

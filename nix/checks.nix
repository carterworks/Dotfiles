{ self, nixpkgs }:

let
  inherit (nixpkgs) lib;
  source = self.outPath;
  nixFiles = lib.filter (lib.hasSuffix ".nix") (lib.filesystem.listFilesRecursive source);
  scylla = self.nixosConfigurations.scylla;
  eltoro = self.nixosConfigurations.eltoro;
  # The hosts decrypt with the overlay's fnox, not nixpkgs' own, so the VM tests must too.
  fleetFnoxTesters =
    (nixpkgs.legacyPackages.x86_64-linux.extend (_: _: { inherit (self.packages.x86_64-linux) fnox; }))
    .testers;
  repositoryChecks =
    system:
    let
      pkgs = nixpkgs.legacyPackages.${system};
      inherit (self.packages.${system}) agent-browser hunk;
      # ./update copies `generated` into the tree; the check keeps them equal.
      skill =
        directory: generated:
        pkgs.runCommandLocal "${directory}-skill-check"
          {
            nativeBuildInputs = [ pkgs.diffutils ];
            passthru = { inherit generated; };
          }
          ''
            diff -u ${source}/agents/skills/generated/${directory}/SKILL.md ${generated}
            touch "$out"
          '';
    in
    {
      agent-browser-skill = skill "agent-browser" (
        pkgs.runCommand "agent-browser-skill-${agent-browser.version}.md" { } ''
          cp "$(${agent-browser}/bin/agent-browser skills path agent-browser)/SKILL.md" "$out"
        ''
      );
      hunk-skill = skill "hunk-review" (
        pkgs.runCommand "hunk-review-skill-${hunk.version}.md" { } ''
          cp "$(${hunk}/bin/hunk skill path)" "$out"
        ''
      );
      nixfmt = pkgs.runCommandLocal "nixfmt-check" { nativeBuildInputs = [ pkgs.nixfmt ]; } ''
        nixfmt --check ${lib.escapeShellArgs nixFiles}
        touch "$out"
      '';
      shellcheck = pkgs.runCommandLocal "shellcheck" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
        shellcheck --severity=warning ${source}/install ${source}/update ${source}/tests/hermes-settings-writable ${source}/infra/truenas/tofu ${source}/infra/raspberrypi/tofu ${source}/nix/tests/fnox-post-quantum.sh
        touch "$out"
      '';
      install =
        pkgs.runCommandLocal "install-check"
          {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.python3
            ];
          }
          ''
            python3 ${source}/test-install.py
            touch "$out"
          '';
      status =
        pkgs.runCommandLocal "status-check"
          {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.git
              pkgs.python3
            ];
          }
          ''
            python3 ${source}/test-status.py
            touch "$out"
          '';
      update =
        pkgs.runCommandLocal "update-check"
          {
            nativeBuildInputs = [
              pkgs.bash
              pkgs.jq
              pkgs.python3
            ];
          }
          ''
            python3 ${source}/test-update.py
            touch "$out"
          '';
      secrets-encrypted =
        pkgs.runCommandLocal "secrets-encrypted-check" { nativeBuildInputs = [ pkgs.python3 ]; }
          ''
            python3 -I ${./tests/secrets-encrypted.py} ${source}
            touch "$out"
          '';
      fnox-post-quantum =
        pkgs.runCommandLocal "fnox-post-quantum-check"
          {
            nativeBuildInputs = [
              self.packages.${system}.fnox
              pkgs.age
              pkgs.openssh
              pkgs.python3
            ];
            SECRETS_CHECK = ./tests/secrets-encrypted.py;
          }
          ''
            ${builtins.readFile ./tests/fnox-post-quantum.sh}
            touch "$out"
          '';
      truenas-protected =
        pkgs.runCommandLocal "truenas-protected-check" { nativeBuildInputs = [ pkgs.python3 ]; }
          ''
            python3 -I ${./tests/truenas-protected.py} ${source}
            touch "$out"
          '';
      raspberrypi-protected =
        pkgs.runCommandLocal "raspberrypi-protected-check" { nativeBuildInputs = [ pkgs.python3 ]; }
          ''
            python3 -I ${./tests/raspberrypi-protected.py} ${source} ${./tests/truenas-protected.py}
            touch "$out"
          '';
      animations-dev-sync =
        pkgs.runCommandLocal "animations-dev-sync-check" { nativeBuildInputs = [ pkgs.python3 ]; }
          ''
            python3 -I ${source}/agents/animations-dev/test_sync.py
            touch "$out"
          '';
      repo-lint = pkgs.runCommandLocal "repo-lint" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 -I ${./tests/repo-lint.py} ${source}
        python3 -I ${source}/nix/tests/test-repo-lint.py
        touch "$out"
      '';
      # Offline: catches a uses: the lockfile lacks. GitHub itself refuses a
      # locked tag that has moved.
      actions-lock =
        pkgs.runCommandLocal "actions-lock-check" { nativeBuildInputs = [ pkgs.gh-actions-lock ]; }
          ''
            cp -r ${source}/.github .github
            HOME=$TMPDIR gh-actions-lock --verify-local --fail-on-warning
            touch "$out"
          '';
      agent-guard = pkgs.runCommandLocal "agent-guard-check" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 -I ${source}/agents/guard/test_guard.py
        touch "$out"
      '';
      opencode-plugins =
        pkgs.runCommandLocal "opencode-plugins-check"
          {
            nativeBuildInputs = [
              pkgs.nodejs
              pkgs.python3
            ];
          }
          ''
            for plugin in agent-guard complaints-box idle-compaction; do
              (cd ${source}/opencode/$plugin && node --test *.test.js)
            done
            touch "$out"
          '';
      rbw = pkgs.runCommandLocal "rbw-check" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 -I ${source}/rbw/test_rbw.py
        touch "$out"
      '';
      copilot-mcp = pkgs.runCommandLocal "copilot-mcp-check" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 ${source}/copilot/test-merge-mcp.py
        touch "$out"
      '';
      ci-report = pkgs.runCommandLocal "ci-report-check" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 ${source}/.github/test-report.py
        touch "$out"
      '';
      obsidian-sync-module =
        assert import ./tests/obsidian-sync.nix { inherit lib; };
        pkgs.runCommandLocal "obsidian-sync-module-check" { } ''
          touch "$out"
        '';
    };
in
{
  aarch64-darwin = repositoryChecks "aarch64-darwin" // {
    inherit (self.packages.aarch64-darwin)
      hex
      rex-client
      nub
      ;
    carters-macbook-pro = self.darwinConfigurations."Carters-MacBook-Pro".system;
  };
  x86_64-linux = repositoryChecks "x86_64-linux" // {
    desktop-theme =
      let
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
        home = scylla.config.home-manager.users.carter;
        inherit (home.dotfiles.desktopTheme) theme themes darkName;
        dark = themes.${darkName};
        obsidian = home.xdg.configFile."desktop-theme/obsidian".source;
        manifest = pkgs.writeText "desktop-theme-check.json" (
          builtins.toJSON {
            inherit (theme) appearance apps colors;
            palettes = lib.mapAttrsToList (_: theme: theme.colors) themes;
            dark = {
              inherit (dark) apps colors;
            };
            files = {
              vicinaeTheme = home.xdg.dataFile."vicinae/themes/${home.dotfiles.desktopTheme.name}.toml".source;
              helixBuiltin = "${pkgs.helix-unwrapped.src}/runtime/themes/${theme.apps.helix}.toml";
              zellijBuiltin = "${pkgs.zellij-unwrapped.src}/zellij-utils/assets/themes/${theme.apps.zellij}.kdl";
              vicinaeDarkTheme = home.xdg.dataFile."vicinae/themes/${darkName}.toml".source;
              helixDarkBuiltin = "${pkgs.helix-unwrapped.src}/runtime/themes/${dark.apps.helix}.toml";
              zellijDarkBuiltin = "${pkgs.zellij-unwrapped.src}/zellij-utils/assets/themes/${dark.apps.zellij}.kdl";
              ghosttyThemes = "${home.programs.ghostty.package}/share/ghostty/themes";
              ghostty = home.xdg.configFile."ghostty/config".source;
              switch = lib.getExe (
                lib.findFirst (package: lib.getName package == "desktop-theme-switch") null home.home.packages
              );
              zed = home.xdg.configFile."zed/themes/desktop-theme.json".source;
              obsidianSettings = home.xdg.configFile."desktop-theme/obsidian.json".source;
              audit =
                (lib.findFirst (package: package.name == "desktop-theme-audit") null home.home.packages).settings;
              obsidianManifest = "${obsidian}/manifest.json";
              obsidianCss = "${obsidian}/theme.css";
              kde = home.xdg.dataFile."color-schemes/${home.dotfiles.desktopTheme.name}.colors".source;
              gtk4Css = home.xdg.configFile."gtk-4.0/gtk.css".source;
              zellij = home.xdg.configFile."zellij/config.kdl".source;
              telegram =
                home.xdg.configFile."desktop-theme/telegram/${home.dotfiles.desktopTheme.name}.tdesktop-theme".source;
            };
          }
        );
      in
      pkgs.runCommandLocal "desktop-theme-check" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 ${source}/nix/modules/home/desktop-theme/test-obsidian-theme.py
        python3 ${source}/nix/modules/home/desktop-theme/test-kde-theme.py
        python3 ${source}/nix/modules/home/desktop-theme/test-live-desktop-theme.py
        python3 ${source}/nix/modules/home/desktop-theme/test-switch-desktop-theme.py
        python3 ${source}/nix/hosts/scylla/test-vicinae-onboarding.py
        python3 ${source}/nix/modules/home/desktop-theme/test-desktop-theme.py ${manifest}
        touch "$out"
      '';
    sunshine-display =
      let
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      in
      pkgs.runCommandLocal "sunshine-display-check"
        {
          nativeBuildInputs = [
            pkgs.bash
            pkgs.coreutils
            pkgs.jq
            pkgs.python3
            pkgs.util-linux
          ];
        }
        ''
          python3 ${source}/nix/hosts/scylla/test-sunshine-display.py
          touch "$out"
        '';
    sunshine-steam-apps =
      let
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      in
      pkgs.runCommandLocal "sunshine-steam-apps-check" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 ${source}/nix/hosts/scylla/test-sunshine-steam-apps.py
        touch "$out"
      '';
    kde-config =
      let
        pkgs = nixpkgs.legacyPackages.x86_64-linux;
      in
      pkgs.runCommandLocal "kde-config-check" { nativeBuildInputs = [ pkgs.python3 ]; } ''
        python3 ${source}/nix/hosts/scylla/test-apply-kde-config.py
        touch "$out"
      '';
    inherit (self.packages.x86_64-linux)
      bambu-studio
      nub
      solidcraft
      ;
    beszel = fleetFnoxTesters.runNixOSTest ./tests/beszel.nix;
    backrest-mounts =
      assert import ./tests/backrest-mounts.nix {
        inherit lib;
        inherit (self.nixosConfigurations.prostagma) config;
      };
      nixpkgs.legacyPackages.x86_64-linux.runCommandLocal "backrest-mounts-check" { } ''
        touch "$out"
      '';
    agent-harness-hosts =
      let
        harnessesOn = import ./tests/agent-harness-hosts.nix { inherit lib; };
        servers = lib.removeAttrs self.nixosConfigurations [ "scylla" ];
        found = lib.filterAttrs (_: packages: packages != [ ]) (
          lib.mapAttrs (_: host: map lib.getName (harnessesOn host.config)) servers
        );
      in
      assert lib.assertMsg (found == { })
        "Agent harnesses run only on scylla and the Mac (each needs its own logins); found: ${builtins.toJSON found}";
      assert lib.assertMsg (
        harnessesOn scylla.config != [ ]
      ) "agent-harness-hosts no longer recognises scylla's harnesses";
      nixpkgs.legacyPackages.x86_64-linux.runCommandLocal "agent-harness-hosts-check" { } ''
        touch "$out"
      '';
    binary-cache = import ./tests/binary-cache.nix { pkgs = nixpkgs.legacyPackages.x86_64-linux; };
    eltoro = eltoro.config.system.build.toplevel;
    eltoro-egress = nixpkgs.legacyPackages.x86_64-linux.testers.runNixOSTest ./tests/eltoro-egress.nix;
    fnox-secrets = fleetFnoxTesters.runNixOSTest ./tests/fnox-secrets.nix;
    hermes-settings-repair = import ./tests/hermes-settings-repair.nix {
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      repair = eltoro.config.systemd.services.hermes-settings-repair.serviceConfig.ExecStart;
      activation = eltoro.config.system.activationScripts.hermes-settings.text;
    };
    jellyfin-public = fleetFnoxTesters.runNixOSTest ./tests/jellyfin-public.nix;
    healthcheck = fleetFnoxTesters.runNixOSTest ./tests/healthcheck.nix;
    jellyfin-outside = fleetFnoxTesters.runNixOSTest ./tests/jellyfin-outside.nix;
    prostagma = self.nixosConfigurations.prostagma.config.system.build.toplevel;
    qbittorrent-storage = import ./tests/qbittorrent-storage.nix {
      pkgs = nixpkgs.legacyPackages.x86_64-linux;
      prostagma = self.nixosConfigurations.prostagma.config;
    };
    scylla = scylla.config.system.build.toplevel;
    # Rex's flake follows this nixpkgs, whose patchelf can break its binary.
    rex = nixpkgs.legacyPackages.x86_64-linux.linkFarm "rex-checks" self.inputs.rex.checks.x86_64-linux;
  };
}

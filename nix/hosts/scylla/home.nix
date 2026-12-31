{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  home = config.home.homeDirectory;

  claudeSettings = {
    attribution = {
      commit = "";
    };
    autoMemoryEnabled = false;
    hooks.PreToolUse = [
      {
        matcher = "Bash|WebFetch";
        hooks = [
          {
            type = "command";
            command = config.lib.dotfiles.agentGuard;
          }
        ];
      }
    ];
  };
  claudeSettingsFile = pkgs.writeText "claude-settings.json" (builtins.toJSON claudeSettings);

  inherit (config.lib.dotfiles) link linkEach;
  kdeMergedFiles = [
    "arkrc"
    "baloofileinformationrc"
    "dolphinrc"
    "gwenviewrc"
    "kded5rc"
    "kwalletrc"
    "okularpartrc"
    "okularrc"
    "xdg-desktop-portal-kderc"
  ];
  kdeSeededFiles = {
    ".local/share/user-places.xbel" = "local-share/user-places.xbel";
  };
  kdeJob =
    mode: file: target:
    "${mode} ${../../../kde + "/${file}"} ${lib.escapeShellArg "${home}/${target}"}";
  kdeJobs =
    map (file: kdeJob "merge" file ".config/${file}") kdeMergedFiles
    ++ lib.mapAttrsToList (target: file: kdeJob "seed" file target) kdeSeededFiles;
in
{
  imports = [
    inputs.hex.homeManagerModules.hex
    ../../modules/home/obsidian-sync.nix
  ];

  programs.hex = {
    enable = true;
    autostart = true;
    installModel = true;
    package = pkgs.hex;
    # hypr/bindings.lua names the portal shortcut by this trigger; change both.
    shortcut = "option+space";
  };

  systemd.user.services.hex = {
    Unit = {
      PartOf = [ "xdg-desktop-portal-hyprland.service" ];
      After = [ "xdg-desktop-portal-hyprland.service" ];
    };
    Install.WantedBy = [ "xdg-desktop-portal-hyprland.service" ];
  };

  dotfiles.desktopTheme = {
    darkName = "nord-dark";
    zenProfile = ".config/zen/jhvzidh2.Default Profile";
  };

  home.activation.kdeConfig = lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ] ''
    run ${pkgs.python3}/bin/python3 ${./apply-kde-config.py} \
      ${lib.concatStringsSep " \\\n  " kdeJobs}
  '';

  home.file =
    lib.filterAttrs (name: _: lib.hasSuffix ".lua" name) (linkEach ".config/hypr" "hypr")
    // linkEach ".config/quickshell" "quickshell"
    // {
      ".claude/CLAUDE.md" = link "agents/AGENTS.md";
    };

  gtk = {
    enable = true;
    font = {
      name = "Inter";
      size = 12;
    };
    theme = {
      name = "Breeze";
      package = pkgs.kdePackages.breeze-gtk;
    };
    iconTheme = {
      name = "Papirus";
      package = pkgs.papirus-icon-theme;
    };
    cursorTheme = {
      name = "Bibata-Modern-Classic";
      package = pkgs.bibata-cursors;
      size = 24;
    };
    gtk2.configLocation = "${config.xdg.configHome}/gtk-2.0/gtkrc";
    gtk3.extraConfig.gtk-application-prefer-dark-theme = false;
    gtk4.theme = config.gtk.theme;
    gtk4.extraConfig.gtk-application-prefer-dark-theme = false;
  };

  xdg.configFile."autostart/switchblade.desktop" = {
    force = true;
    text = ''
      [Desktop Entry]
      Type=Application
      Name=Switchblade
      Exec=switchblade --background
      Terminal=false
      NoDisplay=true
      X-GNOME-Autostart-enabled=true
    '';
  };
  home.activation.switchbladeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    settings=${lib.escapeShellArg config.xdg.configHome}/switchblade/overrides.tsv
    [[ -e "$settings" ]] || run install -Dm600 ${pkgs.writeText "switchblade-overrides.tsv" "# switchblade-overrides v2\nW\t1\nFS\t0\n"} "$settings"
  '';
  xdg.configFile."autostart/steam.desktop" = {
    force = true;
    text = ''
      [Desktop Entry]
      Type=Application
      Name=Steam
      Exec=steam -silent
      Terminal=false
      X-GNOME-Autostart-enabled=true
    '';
  };

  home.packages = [
    pkgs.claude-code
    pkgs.tdl
  ];

  home.activation.claudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    (
      set -eu
      if [ -n "''${DRY_RUN:-}" ]; then
        exit 0
      fi
      settings_dir=${lib.escapeShellArg "${home}/.claude"}
      settings_file="$settings_dir/settings.json"
      if [ -L "$settings_file" ] || { [ -e "$settings_file" ] && [ ! -f "$settings_file" ]; }; then
        echo "claudeSettings: refusing to overwrite non-regular $settings_file" >&2
        exit 1
      fi
      mkdir -p "$settings_dir"
      tmp="$(mktemp "$settings_file.XXXXXX")"
      trap 'rm -f "$tmp"' EXIT
      if [ -f "$settings_file" ]; then
        ${pkgs.jq}/bin/jq -s --slurpfile settings ${claudeSettingsFile} \
          'if length == 0 then {} elif length == 1 and (.[0] | type == "object") then .[0] else error("expected a single JSON object") end | if .attribution == false then . elif .includeCoAuthoredBy == false and .attribution == null then . + { attribution: { commit: "", pr: "" } } else . * $settings[0] end' \
          "$settings_file" >"$tmp"
      else
        ${pkgs.jq}/bin/jq -n --slurpfile settings ${claudeSettingsFile} \
          '$settings[0]' >"$tmp"
      fi
      chmod 600 "$tmp"
      mv -T -- "$tmp" "$settings_file"
    )
  '';

  programs.mangohud = {
    enable = true;
    settings = {
      fps = true;
      fps_metrics = "avg,0.01";
      frametime = true;
      frame_timing = lib.mkForce false;
      frame_timing_detailed = false;
      dynamic_frame_timing = false;

      cpu_stats = true;
      cpu_temp = true;
      cpu_load_change = true;
      cpu_load_value = "60,90";
      core_load = true;
      core_load_change = true;
      core_bars = true;

      gpu_stats = true;
      gpu_temp = true;
      gpu_load_change = true;
      gpu_load_value = "60,90";

      ram = true;
      vram = true;

      fsr = true;
      refresh_rate = true;

      position = "top-right";
      table_columns = 3;
      toggle_hud = "Shift_L+F10";
      background_alpha = lib.mkForce 0.25;
      background_color = lib.mkForce "000000";
      text_outline = lib.mkForce false;

      output_folder = "${config.xdg.stateHome}/mangohud";
      autostart_log = 5;
    };
  };
  systemd.user.tmpfiles.rules = [ "d ${config.xdg.stateHome}/mangohud 0755 - - 30d" ];
}

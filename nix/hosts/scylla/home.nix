{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  home = config.home.homeDirectory;

  claudeMcpServers = {
    browse = {
      type = "stdio";
      command = "browse";
      args = [ "mcp" ];
    };
    context7 = {
      type = "http";
      url = "https://mcp.context7.com/mcp";
      headers.CONTEXT7_API_KEY = "\${CONTEXT7_API_KEY:-}";
    };
    cloudflare = {
      type = "http";
      url = "https://mcp.cloudflare.com/mcp";
    };
    fff = {
      type = "stdio";
      command = "fff-mcp";
      args = [ ];
    };
  };
  claudeMcpServersFile = pkgs.writeText "claude-mcp-servers.json" (builtins.toJSON claudeMcpServers);

  claudeSettings = {
    attribution = {
      commit = "";
    };
    # Durable instructions belong in AGENTS.md and skills, which every harness reads.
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
  # KDE writes state (recent files, window sizes, device IDs) into the files
  # it reads, so a link into the checkout put that state in the repository.
  # These are written as plain files instead: merged files get their listed
  # keys on every switch, seeded files are written only when missing. Only
  # what KDE applications, the KDE file dialog and KWallet read under Hyprland
  # is kept; the Plasma fallback session uses scylla's own files.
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

  # Upstream's Home Manager module supports x86_64-linux only; macOS installs
  # the same package as a system app instead.
  # installModel downloads the speech model from the module's own service, so
  # a fresh host can dictate immediately; it is a no-op once the model is
  # present and checksum-verified.
  programs.hex = {
    enable = true;
    autostart = true;
    installModel = true;
    package = pkgs.hex;
    # The Hyprland bind in hypr/bindings.lua names the portal shortcut by this
    # trigger, so changing it means changing that bind too.
    shortcut = "option+space";
  };

  # Hex's GlobalShortcuts session lives in the Hyprland portal, so a switch that
  # restarts the portal silently drops Alt+Space. Stopping and starting Hex with
  # the portal makes it register its shortcuts again.
  systemd.user.services.hex = {
    Unit = {
      PartOf = [ "xdg-desktop-portal-hyprland.service" ];
      After = [ "xdg-desktop-portal-hyprland.service" ];
    };
    Install.WantedBy = [ "xdg-desktop-portal-hyprland.service" ];
  };

  dotfiles.desktopTheme.zenProfile = ".config/zen/jhvzidh2.Default Profile";

  # Before linkGeneration, so a link left by an older generation becomes a
  # plain file instead of being deleted with that generation.
  home.activation.kdeConfig = lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ] ''
    run ${pkgs.python3}/bin/python3 ${./apply-kde-config.py} \
      ${lib.concatStringsSep " \\\n  " kdeJobs}
  '';

  # kde/kdeglobals stays unlinked: desktopThemeKde edits the live file.
  home.file =
    lib.filterAttrs (name: _: lib.hasSuffix ".lua" name) (linkEach ".config/hypr" "hypr")
    // linkEach ".config/quickshell" "quickshell"
    // {
      ".claude/CLAUDE.md" = link "agents/AGENTS.md";
      ".config/quickshell/wallpaper.jpg" = link "assets/wallpapers/01-miasma.jpg";
      ".config/vicinae/settings.json" = link "vicinae-config.jsonc";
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

  xdg.configFile."autostart/vicinae.desktop" = {
    force = true;
    text = ''
      [Desktop Entry]
      Type=Application
      Name=Vicinae
      Exec=vicinae server
      Terminal=false
      NoDisplay=true
      X-GNOME-Autostart-enabled=true
    '';
  };
  # This desktop is already configured. Closing Vicinae's welcome window does
  # not persist completion; seed its mutable state once, without replacing it.
  home.activation.vicinaeOnboarding = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${pkgs.python3}/bin/python3 ${./complete-vicinae-onboarding.py} ${lib.escapeShellArg config.xdg.stateHome}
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

  home.packages = [ pkgs.claude-code ];

  # Claude Code stores user-scoped MCP servers in ~/.claude.json, which it also
  # mutates at runtime; merge our entries instead of replacing the file.
  home.activation.claudeMcp = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    set -eu
    config_file=${lib.escapeShellArg "${home}/.claude.json"}
    tmp="$(mktemp "$config_file.XXXXXX")"
    if [ -f "$config_file" ]; then
      ${pkgs.jq}/bin/jq --slurpfile servers ${claudeMcpServersFile} \
        '.mcpServers = ((.mcpServers // {}) + $servers[0])' "$config_file" >"$tmp"
    else
      ${pkgs.jq}/bin/jq -n --slurpfile servers ${claudeMcpServersFile} \
        '{ mcpServers: $servers[0] }' >"$tmp"
    fi
    chmod 600 "$tmp"
    mv "$tmp" "$config_file"
  '';

  # Claude Code mutates ~/.claude/settings.json at runtime; merge our entries
  # instead of replacing the file.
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

      # Every frame's time from 5 s after launch, so a stutter during a
      # Moonlight stream can be told apart from one in the game itself.
      output_folder = "${config.xdg.stateHome}/mangohud";
      autostart_log = 5;
    };
  };
  systemd.user.tmpfiles.rules = [ "d ${config.xdg.stateHome}/mangohud 0755 - - 30d" ];
}

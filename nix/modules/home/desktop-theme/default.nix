{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.desktopTheme;
  themes = lib.genAttrs (map (lib.removeSuffix ".nix") (
    builtins.attrNames (builtins.readDir ./themes)
  )) (name: import ./themes/${name}.nix);
  theme = themes.${cfg.name};
  inherit (theme) colors;
  hex = lib.removePrefix "#";
  followsSystem = cfg.darkName != null;
  dark = themes.${cfg.darkName};
  # The themes in use, by name: one, or a light and a dark one.
  used = lib.getAttrs ([ cfg.name ] ++ lib.optional followsSystem cfg.darkName) themes;
  toolkits = lib.mapAttrs (
    name: theme:
    import ./toolkit.nix {
      inherit lib name;
      inherit (theme) colors;
    }
  ) used;
  toolkit = toolkits.${cfg.name};
  kdeSchemes = lib.mapAttrs (name: toolkit: pkgs.writeText "${name}.colors" toolkit.kde) toolkits;
  kdeScheme = kdeSchemes.${cfg.name};
  schemePalette = toolkit: builtins.removeAttrs toolkit.scheme [ "General" ];
  telegramPalette = pkgs.writeText "colors.tdesktop-theme" (
    lib.concatStringsSep "\n" (
      lib.mapAttrsToList (key: color: "${key}: ${color};") {
        windowBg = colors.background;
        windowFg = colors.text;
        windowBgOver = colors.hover;
        windowBgRipple = colors.pressed;
        windowFgOver = colors.hoverText;
        windowSubTextFg = colors.muted;
        windowSubTextFgOver = colors.hoverText;
        windowBoldFg = colors.text;
        windowBoldFgOver = colors.hoverText;
        windowBgActive = colors.selection;
        windowFgActive = colors.text;
        windowActiveTextFg = colors.positive;
        activeButtonBgOver = colors.hover;
        activeButtonBgRipple = colors.pressed;
        activeButtonSecondaryFg = colors.text;
        activeLineFg = colors.focus;
        activeLineFgError = colors.negative;
        lightButtonBgOver = colors.hover;
        lightButtonBgRipple = colors.pressed;
        attentionButtonFg = colors.negative;
        attentionButtonFgOver = colors.negative;
        menuIconFg = colors.muted;
        menuIconFgOver = colors.hoverText;
        menuSubmenuArrowFg = colors.text;
        menuFgDisabled = colors.muted;
        menuSeparatorFg = colors.border;
        placeholderFgActive = colors.muted;
        inputBorderFg = colors.border;
        filterInputBorderFg = colors.focus;
        checkboxFg = colors.muted;
        sliderBgInactive = colors.border;
        tooltipBg = colors.surface;
        tooltipFg = colors.text;
        tooltipBorderFg = colors.border;
        titleBg = colors.background;
        titleFg = colors.muted;
        titleFgActive = colors.text;
        dialogsBg = colors.background;
        dialogsNameFg = colors.text;
        dialogsTextFg = colors.muted;
        dialogsBgOver = colors.hover;
        dialogsBgActive = colors.selection;
        dialogsNameFgActive = colors.text;
        dialogsTextFgActive = colors.text;
        dialogsUnreadBg = colors.positive;
        dialogsUnreadFg = colors.surface;
        historyTextInFg = colors.text;
        historyTextOutFg = colors.text;
        historyLinkInFg = colors.link;
        historyLinkOutFg = colors.link;
        msgInBg = colors.surface;
        msgOutBg = colors.selection;
        msgInBgSelected = colors.hover;
        msgOutBgSelected = colors.hover;
        msgInServiceFg = colors.positive;
        msgOutServiceFg = colors.positive;
        msgInDateFg = colors.muted;
        msgOutDateFg = colors.muted;
        historyComposeAreaBg = colors.background;
        historyComposeAreaFg = colors.text;
        historyComposeAreaFgService = colors.muted;
        historyComposeIconFg = colors.muted;
        historyComposeIconFgOver = colors.text;
      }
    )
  );
  telegramTheme =
    pkgs.runCommandLocal "${cfg.name}.tdesktop-theme"
      {
        nativeBuildInputs = [
          pkgs.zip
          pkgs.imagemagick
        ];
      }
      ''
        cp ${telegramPalette} colors.tdesktop-theme
        magick -size 64x64 'xc:${colors.background}' background.png
        zip -q "$out" colors.tdesktop-theme background.png
      '';
  fishColors =
    { colors, ... }:
    lib.concatStringsSep "\n" (
      lib.mapAttrsToList (key: value: "set -g ${key} ${value}") {
        fish_color_normal = hex colors.text;
        fish_color_command = hex colors.text;
        fish_color_param = hex colors.text;
        fish_color_quote = hex colors.positive;
        fish_color_redirection = hex colors.visited;
        fish_color_end = hex colors.visited;
        fish_color_error = hex colors.negative;
        fish_color_comment = hex colors.muted;
        fish_color_operator = hex colors.warning;
        fish_color_escape = hex colors.visited;
        fish_color_autosuggestion = hex colors.muted;
        fish_color_selection = "${hex colors.text} --background=${hex colors.selection}";
        fish_color_search_match = "${hex colors.text} --background=${hex colors.selection}";
        fish_color_valid_path = "--underline";
        fish_color_cancel = hex colors.negative;
        fish_color_match = "${hex colors.text} --background=${hex colors.selection}";
        fish_color_history_current = "--bold";
        fish_color_cwd = hex colors.positive;
        fish_color_cwd_root = hex colors.negative;
        fish_color_user = hex colors.text;
        fish_color_host = hex colors.text;
        fish_color_host_remote = hex colors.warning;
        fish_color_status = hex colors.negative;
        fish_pager_color_prefix = "${hex colors.text} --bold";
        fish_pager_color_completion = hex colors.text;
        fish_pager_color_description = hex colors.muted;
        fish_pager_color_progress = "${hex colors.text} --background=${hex colors.selection}";
        fish_pager_color_background = "--background=${hex colors.background}";
        fish_pager_color_selected_background = "--background=${hex colors.selection}";
        fish_pager_color_selected_prefix = hex colors.text;
        fish_pager_color_selected_completion = hex colors.text;
        fish_pager_color_selected_description = hex colors.text;
        fish_pager_color_secondary_background = "--background=${hex colors.background}";
        fish_pager_color_secondary_prefix = hex colors.text;
        fish_pager_color_secondary_completion = hex colors.text;
        fish_pager_color_secondary_description = hex colors.muted;
      }
    );
  fzfPalette =
    { colors, ... }:
    {
      bg = colors.background;
      "bg+" = colors.selection;
      fg = colors.text;
      "fg+" = colors.text;
      hl = colors.link;
      "hl+" = colors.link;
      info = colors.muted;
      prompt = colors.text;
      pointer = colors.positive;
      marker = colors.positive;
      border = colors.border;
      header = colors.muted;
    };
  fzfColors =
    theme:
    "--color "
    + lib.concatStringsSep "," (
      lib.mapAttrsToList (name: color: "${name}:${color}") (fzfPalette theme)
    );
  fzfOptions = config.home.sessionVariables.FZF_DEFAULT_OPTS;
  sattyCss =
    { colors, ... }:
    ''
      .outer_box, .toolbar {
        background-color: ${colors.background};
        color: ${colors.text};
      }
      .inner_box { background-color: ${colors.surface}; }
      .toolbar button { color: ${colors.text}; }
      .toolbar button:hover { background-color: ${colors.hover}; color: ${colors.hoverText}; }
      .toolbar button:checked, button.editing { background-color: ${colors.selection}; color: ${colors.selectedText}; }
      .toolbar button:focus-visible { outline-color: ${colors.focus}; }
      .toast { background-color: ${colors.surface}; color: ${colors.text}; border: 1px solid ${colors.border}; }
    '';
  hyprColors =
    { colors, ... }:
    ''
      return {
          active_border = "rgba(${hex colors.accent}ff)",
          inactive_border = "rgba(${hex colors.border}ff)",
      }
    '';
  zenCss =
    { appearance, colors, ... }:
    ''
      :root {
        color-scheme: ${appearance} !important;
        --zen-primary-color: ${colors.accent} !important;
        --zen-main-browser-background: ${colors.background} !important;
        --zen-main-browser-background-toolbar: ${colors.background} !important;
        --zen-colors-primary: ${colors.surface} !important;
        --zen-colors-secondary: ${colors.hover} !important;
        --zen-colors-tertiary: ${colors.background} !important;
        --zen-colors-border: ${colors.border} !important;
        --zen-colors-input-bg: ${colors.surface} !important;
        --zen-dialog-background: ${colors.surface} !important;
        --zen-colors-primary-foreground: ${colors.text} !important;
        --zen-colors-hover-bg: ${colors.hover} !important;
        --zen-urlbar-background: ${colors.surface} !important;
        --toolbox-textcolor: ${colors.text} !important;
        --toolbar-bgcolor: ${colors.background} !important;
        --toolbar-color: ${colors.text} !important;
        --toolbar-field-background-color: ${colors.surface} !important;
        --toolbar-field-color: ${colors.text} !important;
        --toolbar-field-border-color: ${colors.border} !important;
        --toolbar-field-focus-border-color: ${colors.accent} !important;
        --lwt-text-color: ${colors.text} !important;
        --lwt-sidebar-background-color: ${colors.background} !important;
        --lwt-sidebar-text-color: ${colors.text} !important;
        --arrowpanel-background: ${colors.surface} !important;
        --arrowpanel-color: ${colors.text} !important;
        --arrowpanel-border-color: ${colors.border} !important;
        --tab-selected-bgcolor: ${colors.selection} !important;
        --tab-selected-textcolor: ${colors.text} !important;
        --urlbarView-highlight-background: ${colors.selection} !important;
        --urlbarView-highlight-color: ${colors.text} !important;
      }

      .zen-browser-generic-background {
        --zen-main-browser-background: ${colors.background} !important;
        --zen-main-browser-background-toolbar: ${colors.background} !important;
        --zen-main-browser-background-old: ${colors.background} !important;
        --zen-main-browser-background-toolbar-old: ${colors.background} !important;
        --zen-background-opacity: 1 !important;
      }

      .zen-browser-generic-background .zen-browser-grain {
        display: none !important;
      }
    '';
  vicinaeTheme =
    name: theme:
    let
      inherit (theme) colors;
      selection = (theme.apps.vicinae or { }).selection or colors.selection;
    in
    ''
      [meta]
      version = 1
      name = "${name}"
      description = "Shared desktop palette"
      variant = "${theme.appearance}"
      inherits = "vicinae-${theme.appearance}"

      [colors.core]
      background = "${colors.background}"
      foreground = "${colors.text}"
      secondary_background = "${colors.surface}"
      border = "${colors.border}"
      accent = "${colors.accent}"
      accent_foreground = "${colors.background}"

      [colors.accents]
      ${lib.concatStringsSep "\n" (
        lib.mapAttrsToList (name: color: "${name} = ${builtins.toJSON color}") {
          inherit (theme.apps.accents)
            blue
            green
            red
            yellow
            ;
          magenta = theme.apps.accents.mauve;
          purple = theme.apps.accents.mauve;
          cyan = theme.apps.accents.teal;
          orange = theme.apps.accents.peach;
        }
      )}

      [colors.text]
      muted = "${colors.muted}"
      placeholder = "${colors.muted}"
      selection = { background = "${colors.selection}", foreground = "${colors.text}" }

      [colors.list.item.hover]
      background = "${colors.hover}"
      foreground = "${colors.text}"
      secondary_foreground = "${colors.text}"

      [colors.list.item.selection]
      background = "${selection}"
      foreground = "${colors.text}"
      secondary_background = "${selection}"
      secondary_foreground = "${colors.text}"
    '';
  # Zen's own numbering: 0 dark, 1 light, 2 whatever the system prefers.
  zenMode =
    if followsSystem then
      "2"
    else if theme.appearance == "light" then
      "1"
    else
      "0";
  btopThemeText =
    theme:
    lib.concatStringsSep "\n" (
      lib.mapAttrsToList (name: color: "theme[${name}]=${builtins.toJSON color}") theme.apps.btopTheme
    );
  # What a program reads through `current` when it cannot follow the system itself.
  switchedFiles = lib.mapAttrs (
    name: theme:
    pkgs.linkFarm "desktop-theme-${name}" {
      "helix.toml" = pkgs.writeText "helix.toml" "inherits = ${builtins.toJSON theme.apps.helix}\n";
      "btop.theme" =
        if theme.apps ? btopTheme then
          pkgs.writeText "btop.theme" (btopThemeText theme)
        else
          "${pkgs.btop}/share/btop/themes/${theme.apps.btop}.theme";
      "gtk.css" = pkgs.writeText "gtk.css" toolkits.${name}.gtk;
      "satty.css" = pkgs.writeText "satty.css" (sattyCss theme);
      "hypr.lua" = pkgs.writeText "hypr.lua" (hyprColors theme);
      "kde.colors" = kdeSchemes.${name};
    }
  ) used;
  current = "${config.xdg.stateHome}/desktop-theme/current";
  switched =
    file: text:
    if followsSystem then
      { source = config.lib.file.mkOutOfStoreSymlink "${current}/${file}"; }
    else
      { inherit text; };
  modes = lib.mapAttrs' (name: theme: {
    name = theme.appearance;
    value = {
      inherit name;
      files = "${switchedFiles.${name}}";
    };
  }) used;
  switchSettings = pkgs.writeText "desktop-theme-switch.json" (
    builtins.toJSON {
      inherit current;
      kdeglobals = "${config.xdg.configHome}/kdeglobals";
      kdeBase = "${../../../../kde/kdeglobals}";
      applyKde = "${./apply-kde-theme.py}";
      inherit modes;
    }
  );
  switchTheme = pkgs.writeShellApplication {
    name = "desktop-theme-switch";
    runtimeInputs = [
      pkgs.dbus
      pkgs.dconf
      pkgs.procps
      pkgs.hyprland
    ];
    text = ''
      exec ${pkgs.python3}/bin/python3 ${./switch-desktop-theme.py} ${switchSettings} "$@"
    '';
  };
  obsidianSource = pkgs.fetchFromGitHub theme.apps.obsidian.source;
  obsidianTheme = pkgs.runCommandLocal "obsidian-${cfg.name}" { } ''
    mkdir -p "$out"
    cp ${obsidianSource}/manifest.json ${obsidianSource}/theme.css "$out/"
    ${lib.concatMapStringsSep "\n" (replacement: ''
      substituteInPlace "$out/theme.css" --replace-fail \
        ${lib.escapeShellArg replacement.from} ${lib.escapeShellArg replacement.to}
    '') (theme.apps.obsidian.cssReplacements or [ ])}
  '';
  obsidianAppearance = {
    cssTheme = theme.apps.obsidian.name;
    theme =
      if followsSystem then
        "system"
      else if theme.appearance == "light" then
        "moonstone"
      else
        "obsidian";
  };
  obsidianVaults = map (vault: "${config.home.homeDirectory}/${vault}") cfg.obsidianVaults;
  obsidianSettings = pkgs.writeText "obsidian-theme-settings.json" (
    builtins.toJSON {
      vaults = obsidianVaults;
      appearance = obsidianAppearance;
    }
  );
in
{
  options.dotfiles.desktopTheme = {
    name = lib.mkOption {
      type = lib.types.enum (lib.attrNames themes);
      default = "everforest-light-medium";
      description = "Theme shared by the desktop shell, terminal, browser, and editors.";
    };
    darkName = lib.mkOption {
      type = lib.types.nullOr (lib.types.enum (lib.attrNames themes));
      default = null;
      description = ''
        Theme for the dark half of the day. When set, `name` is the light half
        and programs follow the system's colour-scheme preference. Linux only.
      '';
    };
    theme = lib.mkOption {
      type = lib.types.attrs;
      readOnly = true;
      default = theme;
      defaultText = lib.literalMD "the theme selected by `name`";
      description = "The selected theme's palette and per-program settings.";
    };
    themes = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      readOnly = true;
      default = themes;
      defaultText = lib.literalMD "every theme in `themes/`";
      description = "Every available theme, by name.";
    };
    zenProfile = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Existing Zen profile path, relative to the home directory. Does not change profiles.ini.";
    };
    obsidianVaults = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = "Obsidian vault paths relative to the home directory. Only appearance and theme files are managed.";
    };
  };

  config = lib.mkMerge [
    {
      assertions = lib.optionals followsSystem [
        {
          assertion = theme.appearance == "light" && dark.appearance == "dark";
          message = "dotfiles.desktopTheme: with darkName set, name must be a light theme and darkName a dark one.";
        }
        {
          assertion =
            theme.apps.zed.source == dark.apps.zed.source && theme.apps.obsidian == dark.apps.obsidian;
          message = "dotfiles.desktopTheme: Zed and Obsidian load one theme source, so both themes must share it.";
        }
        {
          assertion = pkgs.stdenv.hostPlatform.isLinux;
          message = "dotfiles.desktopTheme.darkName: the switch for Helix and btop needs dconf and systemd.";
        }
      ];

      programs.ghostty.settings =
        if followsSystem then
          {
            theme = "light:${theme.ghostty.theme},dark:${dark.ghostty.theme}";
            window-theme = "system";
            # Every window would announce every switch.
            app-notifications = "no-config-reload";
          }
        else
          theme.ghostty // { window-theme = theme.appearance; };
      programs.helix.settings.theme = if followsSystem then "desktop" else theme.apps.helix;
      programs.zellij.settings = {
        theme = theme.apps.zellij;
        themes = lib.concatMapAttrs (
          _: theme:
          lib.optionalAttrs (theme.apps ? zellijTheme) {
            ${theme.apps.zellij} = theme.apps.zellijTheme;
          }
        ) used;
      }
      // lib.optionalAttrs followsSystem {
        theme_light = theme.apps.zellij;
        theme_dark = dark.apps.zellij;
      };
      # Unset, delta asks the terminal for its background.
      programs.delta.options = lib.mkIf (!followsSystem) { light = theme.appearance == "light"; };
      programs.btop = {
        enable = true;
        settings.color_theme = if followsSystem then "desktop" else theme.apps.btop;
        themes = lib.optionalAttrs (!followsSystem && theme.apps ? btopTheme) {
          ${theme.apps.btop} = btopThemeText theme;
        };
      };
      home.packages = [
        (pkgs.writeShellApplication rec {
          name = "desktop-theme-audit";
          text = ''
            exec ${pkgs.python3}/bin/python3 ${./audit-desktop-theme.py} ${passthru.settings}
          '';
          passthru.settings = pkgs.writeText "live-desktop-theme.json" (
            builtins.toJSON {
              files = lib.listToAttrs (
                map
                  (file: {
                    name = "${config.xdg.configHome}/${file}";
                    value = config.xdg.configFile.${file}.source;
                  })
                  (
                    [
                      "opencode/cli.json"
                      "helix/config.toml"
                      "zellij/config.kdl"
                      "zed/settings.json"
                      "zed/themes/desktop-theme.json"
                      "fish/config.fish"
                    ]
                    ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
                      "desktop-theme/zen.css"
                      "gtk-4.0/gtk.css"
                    ]
                    # Otherwise these are links that change with the mode.
                    ++ lib.optionals (pkgs.stdenv.hostPlatform.isLinux && !followsSystem) [
                      "gtk-3.0/colors.css"
                      "gtk-4.0/colors.css"
                      "satty/overrides.css"
                    ]
                  )
              );
              kde = "${config.xdg.configHome}/kdeglobals";
              palettes = lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux (
                lib.mapAttrs (_: schemePalette) toolkits
              );
              vaults = obsidianVaults;
              switched = if followsSystem then { inherit current modes; } else null;
              appearance = obsidianAppearance;
            }
          );
        })
      ];
      # Global values shadow old mutable universal colors without discarding them.
      programs.fish.interactiveShellInit = lib.mkAfter (
        (
          if followsSystem then
            ''
              function __desktop_theme --on-variable fish_terminal_color_theme
                  if test "$fish_terminal_color_theme" = dark
              ${fishColors dark}
              set -gx FZF_DEFAULT_OPTS ${lib.escapeShellArg (fzfOptions + " " + fzfColors dark)}
                  else
              ${fishColors theme}
              set -gx FZF_DEFAULT_OPTS ${lib.escapeShellArg fzfOptions}
                  end
              end
              __desktop_theme
            ''
          else
            # Refresh even in terminals inheriting an already-loaded HM environment.
            fishColors theme + "\nset -gx FZF_DEFAULT_OPTS ${lib.escapeShellArg fzfOptions}\n"
        )
      );
      programs.fzf = {
        enableFishIntegration = false; # fzf-fish owns the bindings.
        defaultOptions = [
          "--cycle"
          "--layout=reverse"
          "--border"
          "--height=90%"
          "--preview-window=wrap"
          "--marker=*"
        ];
        colors = fzfPalette theme;
      };
      programs.zed-editor.userSettings.theme = {
        mode = if followsSystem then "system" else theme.appearance;
        light = theme.apps.zed.name;
        dark = if followsSystem then dark.apps.zed.name else theme.apps.zed.name;
      };

      xdg.configFile = {
        "opencode/cli.json" = {
          force = true;
          text = builtins.toJSON (
            builtins.fromJSON (builtins.readFile ../../../../opencode/cli.json)
            // {
              theme = {
                name = theme.apps.opencode;
                mode = if followsSystem then "system" else theme.appearance;
              };
            }
          );
        };
        "zed/themes/desktop-theme.json".source = pkgs.fetchurl theme.apps.zed.source;
        "desktop-theme/obsidian.json".source = obsidianSettings;
        "desktop-theme/obsidian".source = obsidianTheme;
      };

      home.file = lib.listToAttrs (
        map (vault: {
          name = "${vault}/.obsidian/themes/${theme.apps.obsidian.name}";
          value.source = obsidianTheme;
        }) cfg.obsidianVaults
      );

      home.activation.desktopThemeObsidian = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
        run ${pkgs.python3}/bin/python3 ${./apply-obsidian-theme.py} ${obsidianSettings}
      '';
    }
    (lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
      gtk.gtk3.extraCss = "@import 'colors.css';";
      gtk.gtk4.extraCss = "@import 'colors.css';";
      gtk.gtk3.extraConfig.gtk-application-prefer-dark-theme = lib.mkForce (theme.appearance == "dark");
      gtk.gtk4.extraConfig.gtk-application-prefer-dark-theme = lib.mkForce (theme.appearance == "dark");

      xdg.configFile = {
        "desktop-theme/telegram/${cfg.name}.tdesktop-theme".source = telegramTheme;
        "desktop-theme/heroic/${cfg.name}.css".text = ''
          body.${cfg.name} {
            --background: ${colors.background};
            --background-darker: ${colors.background};
            --background-lighter: ${colors.surface};
            --background-secondary: ${colors.surface};
            --body-background: ${colors.background};
            --current-background: ${colors.background};
            --input-background: ${colors.surface};
            --modal-background: ${colors.surface};
            --modal-border: ${colors.border};
            --navbar-background: ${colors.background};
            --navbar-active-background: ${colors.selection};
            --navbar-active: ${colors.text};
            --navbar-inactive: ${colors.muted};
            --navbar-accent: ${colors.positive};
            --text-default: ${colors.text};
            --text-secondary: ${colors.muted};
            --text-tertiary: ${colors.text};
            --text-quartenary: ${colors.border};
            --text-hover: ${colors.hoverText};
            --text-title: ${colors.text};
            --text-gametitle: ${colors.text};
            --primary: ${colors.positive};
            --primary-hover: ${colors.focus};
            --accent: ${colors.positive};
            --accent-overlay: ${colors.focus};
            --primary-button: ${colors.positive};
            --secondary-button: ${colors.link};
            --secondary-button-overlay: ${colors.focus};
            --play-button: ${colors.positive};
            --install-button: ${colors.link};
            --link-highlight: ${colors.link};
            --divider: ${colors.border};
            --action-icon: ${colors.muted};
            --action-icon-hover: ${colors.text};
            --icons-background: ${colors.surface};
            --search-bar-background: ${colors.surface};
            --search-bar-border: ${colors.border};
            --success: ${colors.positive};
            --danger: ${colors.negative};
            --status-success: ${colors.positive};
            --status-warning: ${colors.warning};
            --status-danger: ${colors.negative};
            --osk-background: ${colors.background};
            --osk-button-background: ${colors.surface};
            --osk-button-border: ${colors.border};
          }
        '';
        "satty/overrides.css" = switched "satty.css" (sattyCss theme);
        "gtk-3.0/colors.css" = {
          force = true;
        }
        // switched "gtk.css" toolkit.gtk;
        "gtk-4.0/colors.css" = {
          force = true;
        }
        // switched "gtk.css" toolkit.gtk;
        "gtk-3.0/gtk.css".force = true;
        "vicinae/desktop-theme.json".text = builtins.toJSON {
          theme = {
            light.name = cfg.name;
            dark.name = if followsSystem then cfg.darkName else cfg.name;
          };
        };
        "hypr/desktop-colors.lua" = switched "hypr.lua" (hyprColors theme);
        "desktop-theme/zen.css".text =
          zenCss theme
          + lib.optionalString followsSystem ''
            @media (prefers-color-scheme: dark) {
            ${zenCss dark}
            }
          '';
      };

      xdg.dataFile =
        lib.mapAttrs' (name: scheme: {
          name = "color-schemes/${name}.colors";
          value.source = scheme;
        }) kdeSchemes
        // lib.mapAttrs' (name: theme: {
          name = "vicinae/themes/${name}.toml";
          value = {
            force = true;
            text = vicinaeTheme name theme;
          };
        }) used;

      home.file = lib.mkIf (cfg.zenProfile != null) {
        "${cfg.zenProfile}/chrome/userChrome.css".text = ''
          @import url("file://${config.xdg.configHome}/desktop-theme/zen.css");
        '';
        "${cfg.zenProfile}/user.js".text = ''
          user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
          user_pref("browser.theme.content-theme", ${zenMode});
          user_pref("browser.theme.toolbar-theme", ${zenMode});
        '';
      };

      home.activation.desktopThemeKde =
        if followsSystem then
          # Before the links that point into it, or Hyprland reloads without its colours.
          lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ] "run ${lib.getExe switchTheme}"
        else
          lib.hm.dag.entryAfter [ "linkGeneration" ] ''
            run ${pkgs.python3}/bin/python3 ${./apply-kde-theme.py} \
              ${lib.escapeShellArg "${config.xdg.configHome}/kdeglobals"} ${kdeScheme} ${lib.escapeShellArg cfg.name} ${../../../../kde/kdeglobals}
            run ${pkgs.dbus}/bin/dbus-send --session /KGlobalSettings org.kde.KGlobalSettings.notifyChange int32:0 int32:0
          '';
    })
    (lib.mkIf followsSystem {
      home.packages = [ switchTheme ];
      xdg.configFile."helix/themes/desktop.toml" = switched "helix.toml" "";
      xdg.configFile."btop/themes/desktop.theme" = switched "btop.theme" "";
      systemd.user.services.desktop-theme-switch = {
        Unit = {
          Description = "Match Helix, btop, GTK, KDE and Hyprland to the system's light/dark preference";
          PartOf = [ "graphical-session.target" ];
          After = [ "graphical-session.target" ];
        };
        Service = {
          ExecStart = "${lib.getExe switchTheme} --follow";
          Restart = "always";
          RestartSec = 2;
        };
        Install.WantedBy = [ "graphical-session.target" ];
      };
    })
  ];
}

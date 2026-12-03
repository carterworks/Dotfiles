{ lib, ... }:

{
  home.stateVersion = "26.11";
  home.sessionVariables.EZA_ICON_SPACING = "2";

  programs.home-manager.enable = true;
  programs.direnv = {
    enable = true;
    enableFishIntegration = true;
  };
  programs.fish.enable = true;
  # Fish's half of the REX_BIN_DIR hook in nix/modules/common.nix; last, so
  # nothing moves another directory in front of it.
  programs.fish.interactiveShellInit = lib.mkAfter ''
    if set -q REX_BIN_DIR; and test -n "$REX_BIN_DIR"
        fish_add_path --path --prepend --move "$REX_BIN_DIR"
    end
  '';
  programs.zsh.enable = true;
  programs.atuin.enable = true;
  programs.starship.enable = true;
  programs.git.enable = true;

  programs.eza = {
    enable = true;
    icons = "auto";
    extraOptions = [
      "--classify=auto"
      "--group-directories-first"
    ];
  };
  programs.fzf = {
    enable = true;
    historyWidget.command = "";
  };
  programs.zoxide = {
    enable = true;
    options = [
      "--cmd"
      "cd"
    ];
  };
  programs.yazi = {
    enable = true;
    shellWrapperName = "yy";
  };

  programs.helix = {
    enable = true;
    settings = {
      editor.whitespace.render = "all";
      editor.indent-guides.render = true;
      keys.normal = {
        C-s = ":w";
        C-x = ":q";
      };
    };
  };
  programs.zellij = {
    enable = true;
    settings = {
      default_mode = "locked";
      show_startup_tips = false;
      show_release_notes = false;
      osc8_hyperlinks = true;
    };
  };
}

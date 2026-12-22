# Nord's own Polar Night palette: https://www.nordtheme.com/docs/colors-and-palettes
let
  light = import ./nord-light.nix;
in
{
  appearance = "dark";
  colors = {
    background = "#2e3440";
    surface = "#3b4252";
    hover = "#434c5e";
    pressed = "#4c566a";
    border = "#4c566a";
    accent = "#88c0d0";
    text = "#e5e9f0";
    muted = "#c3cad7";
    hoverText = "#eceff4";
    focus = "#88c0d0";
    selection = "#434c5e";
    selectedText = "#eceff4";
    # Lighter than Nord's red and purple, which fall below 4.5:1 as text here.
    link = "#88c0d0";
    visited = "#c9a9c4";
    negative = "#e6a0a7";
    positive = "#a3be8c";
    warning = "#ebcb8b";
  };
  ghostty.theme = "Nord";
  apps = {
    helix = "nord";
    opencode = "nord";
    btop = "nord";
    zellij = "nord";
    vicinae.selection = "#55617a";
    accents = {
      mauve = "#b48ead";
      green = "#a3be8c";
      yellow = "#ebcb8b";
      red = "#bf616a";
      blue = "#81a1c1";
      teal = "#8fbcbb";
      peach = "#d08770";
    };
    zed = light.apps.zed // {
      name = "Nord Dark";
    };
    # The one theme covers both modes.
    inherit (light.apps) obsidian;
  };
}

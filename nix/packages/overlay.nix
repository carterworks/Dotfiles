{ inputs }:

final: prev:

let
  inherit (prev.stdenv.hostPlatform) isDarwin isLinux system;
  localPackage = path: final.callPackage path { };
in
{
  inherit (inputs.numtide-llm-agents.packages.${system})
    agent-browser
    claude-code
    codex
    hunk
    opencode-browse
    opencode2
    opencode2-desktop
    openspec
    ;
  hermes-agent = inputs.hermes-agent.packages.${system}.default;
  zen-browser = inputs.zen-browser.packages.${system}.beta;
  baku = localPackage ./baku.nix;
  crypt = localPackage ./crypt.nix;
  fleet-status = localPackage ./fleet-status.nix;
  fnox = final.callPackage ./fnox.nix { inherit (prev) fnox; };
  helium = localPackage ./helium.nix;
  hex = final.callPackage ./hex.nix { hexSource = inputs.hex; };
  klad = final.callPackage ./klad.nix { kladSource = inputs.klad; };
  mattpocock-skills = final.callPackage ./mattpocock-skills.nix { inherit inputs; };
  modern-web-guidance = localPackage ./modern-web-guidance.nix;
  nub = localPackage ./nub.nix;
  # Upstream publishes self-contained nightly builds, so these wrap them instead
  # of using llm-agents' source builds.
  t3code-cli = localPackage ./t3code-cli.nix;
  t3code-nightly = localPackage ./t3code-nightly.nix;
  tstack-skills = final.callPackage ./tstack-skills.nix { inherit inputs; };
}
// prev.lib.optionalAttrs isDarwin {
  rex-client = localPackage ./rex-client.nix;
  vorssaint = localPackage ./vorssaint.nix;
}
// prev.lib.optionalAttrs isLinux {
  bambu-studio = localPackage ./bambu-studio.nix;
  discord-phoenix = final.callPackage ./discord-phoenix.nix {
    patcherSource = inputs.discord-phoenix-patcher;
  };
  ship-of-harkinian = localPackage ./ship-of-harkinian.nix;
  solidcraft = localPackage ./solidcraft.nix;
}

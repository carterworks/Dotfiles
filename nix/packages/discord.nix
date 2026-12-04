# Discord 1.0.171 no longer loads modules from ~/.config/discord/<version>/modules,
# where nixpkgs stages them, so it dies with "Cannot find module
# 'discord_desktop_core'". This backports nixpkgs 6199c76f81d2. See TODO.md.
{ discord, jq }:

discord.override {
  unwrappedDiscord = discord.unwrappedDiscord.overrideAttrs (old: {
    nativeBuildInputs = old.nativeBuildInputs ++ [ jq ];
    postInstall = ''
      for app in $out/opt/*/; do
        jq --arg root "''${app}modules" '. + { disableUpdater: true, localModulesRoot: $root }' \
          "$app/resources/build_info.json" > build_info.json
        install -m444 build_info.json "$app/resources/build_info.json"
      done
    ''
    + (old.postInstall or "");
  });
}

{
  fleet,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  deployKey = "/run/secrets/github/tv-screensaver-deploy-key";
  port = 8790;
in
{
  imports = [ inputs.tv-screensaver.nixosModules.default ];

  services.tv-screensaver = {
    enable = true;
    inherit port;
    database.enable = true;
    immich = {
      url = "http://127.0.0.1:2283";
      apiKeyFile = "/run/secrets/tv-screensaver/immich-api-key";
    };
    homeAssistant = {
      url = "http://homeassistant:8123";
      tokenFile = "/run/secrets/tv-screensaver/hass-token";
    };
    settings.control.remoteEntity = "remote.living_room_tv";
    settings.sources = {
      albums = [ "a0de98ad-36a8-4e7f-9ebc-a8cd6c27b0fa" ];
      people = [
        "8032d83a-4f2b-4456-a45a-b171db6bf00c"
        "26d56cea-1b3b-415e-97b7-8af5e25425e8"
      ];
    };
    lan = {
      enable = true;
      address = fleet.lan.prostagma;
      allowFrom = [ "192.168.5.227" ];
    };
  };

  dotfiles.fnox.secrets = {
    TV_SCREENSAVER_DEPLOY_KEY = {
      path = deployKey;
      requiredBy = [
        "multi-user.target"
        "nixos-upgrade.service"
      ];
    };
  }
  //
    lib.mapAttrs
      (_: name: {
        path = "/run/secrets/tv-screensaver/${name}";
        file = builtins.path {
          path = "${inputs.tv-screensaver}/fnox.toml";
          name = "tv-screensaver-fnox.toml";
        };
        requiredBy = [ "tv-screensaver.service" ];
      })
      {
        TV_SCREENSAVER_IMMICH_API_KEY = "immich-api-key";
        TV_SCREENSAVER_HASS_TOKEN = "hass-token";
      };

  systemd.services.tailscale-services.script = lib.mkAfter ''
    "$tailscale" serve --service=svc:tv-screensaver --https=443 http://127.0.0.1:${toString port}
  '';

  programs.ssh = {
    knownHosts."github.com".publicKey =
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl";
    extraConfig = ''
      Match host github.com localuser root
        IdentityFile ${deployKey}
    '';
  };
}

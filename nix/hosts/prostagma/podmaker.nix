{
  fleet,
  inputs,
  lib,
  pkgs,
  ...
}:

let
  apps = toString fleet.nasIds.apps;
  dataDir = "/srv/apps/podmaker/data";

  podmaker = pkgs.buildGoModule {
    name = "podmaker";
    src = "${inputs.slop}/podmaker";
    vendorHash = null;
    ldflags = [ "-X github.com/carterworks/podmaker/internal/buildinfo.Commit=${inputs.slop.rev}" ];
  };

  image = pkgs.dockerTools.streamLayeredImage {
    name = "podmaker";
    tag = "latest";
    extraCommands = "mkdir -m 1777 tmp";
    config.Entrypoint = [ "${podmaker}/bin/podmaker" ];
    config.Env = [
      "DATA_DIR=/data"
      "HOME=/tmp"
      "SSL_CERT_FILE=${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      "YTDLP_PATH=${lib.getExe pkgs.yt-dlp}"
    ];
  };
in
{
  systemd.tmpfiles.rules = [
    "d /srv/apps/podmaker 0755 ${apps} ${apps} -"
    "d ${dataDir} 0755 ${apps} ${apps} -"
  ];

  virtualisation.oci-containers.containers.podmaker = {
    image = "${image.imageName}:${image.imageTag}";
    imageStream = image;
    ports = [ "127.0.0.1:8090:8080/tcp" ];
    volumes = [ "${dataDir}:/data" ];
    environment = {
      PUBLIC_BASE_URL = "https://podmaker.${fleet.tailnetDomain}";
      PODCAST_AUTHOR = "Carter McBride";
    };
    extraOptions = [
      "--pull=never"
      "--user=${apps}:${apps}"
      "--cap-drop=ALL"
      "--security-opt=no-new-privileges=true"
    ];
  };

  systemd.services.docker-podmaker = {
    after = [ "prostagma-app-storage.service" ];
    requires = [ "prostagma-app-storage.service" ];
    unitConfig.RequiresMountsFor = [ dataDir ];
  };
}

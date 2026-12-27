{
  config,
  fleet,
  lib,
  pkgs,
  ...
}:

let
  domain = "id.cartermcbri.de";
  address = "127.0.0.1:8092";
  dataDir = "/srv/apps/rauthy";
  callback = "/oidc/rauthy/callback";
  inherit (config.dotfiles.fnox) secrets;

  gatedApps.sonarr = 30113;

  origin = name: "https://${name}.${fleet.tailnetDomain}";
  client =
    id: extra:
    {
      inherit id;
      enabled = true;
      flows_enabled = [ "authorization_code" ];
      access_token_alg = "RS256";
      id_token_alg = "RS256";
      auth_code_lifetime = 60;
      access_token_lifetime = 1800;
      scopes = lib.splitString " " "openid profile email";
      default_scopes = [ "openid" ];
      force_mfa = false;
    }
    // extra;

  clients = (pkgs.formats.json { }).generate "rauthy-clients.json" (
    [
      (client "audiobookshelf" {
        challenges = [ "S256" ];
        redirect_uris = map (path: "${origin "audiobookshelf"}/auth/openid/${path}") [
          "callback"
          "mobile-redirect"
        ];
      })
    ]
    ++ lib.mapAttrsToList (
      name: _:
      client name {
        secret = "generate";
        redirect_uris = [ "${origin name}${callback}" ];
        allowed_origins = [ (origin name) ];
        restrict_group_prefix = "admin";
      }
    ) gatedApps
  );

  settings = (pkgs.formats.toml { }).generate "rauthy.toml" {
    # Gated apps are reached over the tailnet and the login page is not, so one browser has two addresses.
    access.session_validate_ip = false;
    # Caddy always overwrites this header but passes on a client's own X-Real-IP, Rauthy's first choice.
    access.peer_ip_header_name = "x-forwarded-for";
    bootstrap = {
      admin_email = "carter@carter.works";
      password_argon2id = "$argon2id$v=19$m=131072,t=4,p=8$UkpweUY3MWdyU29SSko3dGVVQUhiMg$jZpjOXVl/aNwNqUzXwmh3/347EvUL1xBTRVYJ4KAPP8";
      bootstrap_dir = "/run/rauthy";
      reconcile = true;
    };
    cluster = {
      node_id = 1;
      data_dir = dataDir;
      listen_addr_api = "127.0.0.1";
      listen_addr_raft = "127.0.0.1";
      secret_raft = "$SECRETS";
      secret_api = "$SECRETS";
    };
    encryption.keys = [ "$SECRETS" ];
    encryption.key_active = "$SECRETS";
    server = {
      listen_address = "127.0.0.1";
      port_http = 8092;
      scheme = "http";
      pub_url = domain;
      proxy_mode = true;
      trusted_proxies = [ "127.0.0.1/32" ];
    };
    webauthn.rp_id = domain;
    webauthn.rp_origin = "https://${domain}:443";
  };
in
{
  systemd.services.rauthy = {
    wantedBy = [ "multi-user.target" ];
    after = [ "prostagma-app-storage.service" ];
    requires = [ "prostagma-app-storage.service" ];
    unitConfig.RequiresMountsFor = [ dataDir ];
    preStart = ''
      ${lib.getExe pkgs.jq} --rawfile secret "$CREDENTIALS_DIRECTORY/audiobookshelf" \
        'map(.secret //= { Plain: $secret })' ${clients} > /run/rauthy/clients.json
    '';
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.rauthy} serve -c ${settings} -s %d/secrets.toml";
      LoadCredential = [
        "secrets.toml:${secrets.RAUTHY_SECRETS.path}"
        "audiobookshelf:${secrets.RAUTHY_AUDIOBOOKSHELF_CLIENT_SECRET.path}"
      ];
      User = "rauthy";
      RuntimeDirectory = "rauthy";
      RuntimeDirectoryMode = "0700";
      UMask = "0077";
      Restart = "on-failure";
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
      ReadWritePaths = [ dataDir ];
    };
  };

  users.users.rauthy = {
    isSystemUser = true;
    group = "rauthy";
  };
  users.groups.rauthy = { };
  systemd.tmpfiles.rules = [ "d ${dataDir} 0700 rauthy rauthy -" ];

  services.cloudflare-dyndns.domains = [ domain ];
  services.caddy.virtualHosts = {
    ${domain} = {
      useACMEHost = "cartermcbri.de";
      extraConfig = ''
        bind ${fleet.lan.prostagma}
        reverse_proxy ${address}
      '';
    };
  }
  // lib.mapAttrs' (
    name: port:
    lib.nameValuePair "http://${name}.${fleet.tailnetDomain}" {
      extraConfig = ''
        bind 127.0.0.1 ::1
        handle ${callback} {
          reverse_proxy ${address} {
            rewrite /auth/v1/clients/${name}/forward_auth/callback?{query}
            header_up X-Forwarded-Proto https
          }
        }
        handle {
          forward_auth ${address} {
            uri /auth/v1/clients/${name}/forward_auth?redirect_state=302
            header_up X-Forwarded-Proto https
          }
          reverse_proxy 127.0.0.1:${toString port}
        }
      '';
    }
  ) gatedApps;

  dotfiles.fnox.secrets =
    lib.genAttrs [ "RAUTHY_SECRETS" "RAUTHY_AUDIOBOOKSHELF_CLIENT_SECRET" ]
      (name: {
        path = "/run/secrets/rauthy/${name}";
        requiredBy = [ "rauthy.service" ];
      });
}

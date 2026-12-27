{
  config,
  fleet,
  pkgs,
  lib,
  ...
}:

let
  inherit (fleet) tailnetDomain;

  authPortalPort = 8443;

  authServiceUrl = "https://authelia.${tailnetDomain}";

  secretsDir = "/run/secrets/authelia";

  stateDir = "/var/lib/authelia-main";

  usersFile = pkgs.writeText "authelia-users.yml" ''
    users:
      carter:
        displayname: Carter McBride
        password: "$argon2id$v=19$m=65536,t=3,p=4$jCWL8KuanYCGLrfjxBrx/Q$ALGHnP4lj8IzqrDWJxu5t1UMAFYc6lbayM0bt2QZxgE"
        # Immich matches the login to its account by this address.
        email: carter@carter.works
        groups:
          - admins
  '';

  immichClientSecret = "$pbkdf2-sha512$310000$vub0ivsDB5zuFb2XCW5YCA$M2lxXuPv4070S3/uDqNos5yLS8jvAlTy/p/PyGBj76N/kgHB6EvAeFeLrXwHHk4ljKeu01VelJoU4yCs.XnNpA";

  gatedApps = {
    radarr.port = 30025;
    prowlarr.port = 30050;
    qbittorrent.port = 38080;
    bazarr = {
      port = 6767;
      bypassPaths = [ "/api/*" ];
    };
    # Backrest has no login of its own and reads every home: this gate is its only lock.
    backrest.port = 9898;
    podmaker = {
      port = 8090;
      bypassPaths = lib.splitString " " "/feed/* /media/* /images/* /healthz";
    };
    beszel = {
      port = 8091;
      bypassPaths = [ "/api/beszel/agent-connect" ];
      hideAuthorizationFromGate = true;
    };
  };
in
{
  services.authelia.instances.main = {
    enable = true;

    secrets = with config.dotfiles.fnox.secrets; {
      jwtSecretFile = AUTHELIA_JWT_SECRET.path;
      sessionSecretFile = AUTHELIA_SESSION_SECRET.path;
      storageEncryptionKeyFile = AUTHELIA_STORAGE_ENCRYPTION_KEY.path;
      oidcHmacSecretFile = AUTHELIA_OIDC_HMAC_SECRET.path;
      oidcIssuerPrivateKeyFile = AUTHELIA_OIDC_ISSUER_PRIVATE_KEY.path;
    };

    settings = {
      theme = "auto";
      log.level = "info";

      server.address = "tcp://127.0.0.1:9091/";

      authentication_backend.file.path = usersFile;

      session.cookies = [
        {
          domain = tailnetDomain;
          authelia_url = authServiceUrl;
        }
      ];

      storage.local.path = "${stateDir}/db.sqlite3";

      notifier.filesystem.filename = "${stateDir}/notification.txt";

      access_control = {
        default_policy = "one_factor";

        rules = [
          {
            domain = "backrest.${tailnetDomain}";
            subject = [ "group:admins" ];
            policy = "one_factor";
          }
          {
            domain = "backrest.${tailnetDomain}";
            policy = "deny";
          }
        ];
      };

      identity_providers.oidc.clients = [
        {
          client_id = "immich";
          client_name = "Immich";
          client_secret = immichClientSecret;
          public = false;
          authorization_policy = "one_factor";

          redirect_uris = [
            "https://immich.${tailnetDomain}/auth/login"
            "https://immich.${tailnetDomain}/user-settings"

            "https://immich.${tailnetDomain}/api/oauth/mobile-redirect"
          ];

          scopes = [
            "openid"
            "profile"
            "email"
          ];

          token_endpoint_auth_method = "client_secret_post";

          consent_mode = "implicit";
        }
      ];
    };
  };

  services.caddy.virtualHosts = lib.mapAttrs' (
    name: app:
    let
      hasBypass = app ? bypassPaths;
      dropAuthorization = lib.optionalString (
        app ? hideAuthorizationFromGate
      ) "\nheader_up -Authorization";
    in
    lib.nameValuePair "http://${name}.${tailnetDomain}" {
      extraConfig = ''
        bind 127.0.0.1 ::1

        ${lib.optionalString hasBypass "@unprotected not path ${lib.concatStringsSep " " app.bypassPaths}\n"}
        route {
          request_header -Remote-*

          forward_auth ${lib.optionalString hasBypass "@unprotected "}127.0.0.1:9091 {
            uri /api/authz/forward-auth
            copy_headers Remote-User Remote-Groups Remote-Email Remote-Name

            header_up X-Original-URL "https://{host}{uri}"
            header_up X-Forwarded-Proto https${dropAuthorization}
          }

          reverse_proxy 127.0.0.1:${toString app.port}
        }
      '';
    }
  ) gatedApps;

  networking.firewall.allowedTCPPorts = [ authPortalPort ];

  dotfiles.fnox.secrets =
    lib.mapAttrs
      (_: file: {
        path = "${secretsDir}/${file}";
        requiredBy = [ "authelia-main.service" ];
      })
      {
        AUTHELIA_JWT_SECRET = "jwt_secret";
        AUTHELIA_SESSION_SECRET = "session_secret";
        AUTHELIA_STORAGE_ENCRYPTION_KEY = "storage_encryption_key";
        AUTHELIA_OIDC_HMAC_SECRET = "oidc_hmac_secret";
        AUTHELIA_OIDC_ISSUER_PRIVATE_KEY = "oidc_issuer_private.pem";
      };
}

{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.kaneo;

  # Upstream hardcodes :1337 with no PORT env var.
  apiPort = 1337;

  # `http(s)://host[:port]` → { host, port } or null (anchored, rejects paths).
  parseUri =
    uri:
    let
      m = builtins.match "https?://([^:/?#]+)(:([0-9]{1,5}))?" uri;
    in
    if m == null then
      null
    else
      {
        host = builtins.elemAt m 0;
        port = builtins.elemAt m 2;
      };

  publicUri = parseUri cfg.publicUri;
  kaneoApiUrl = "${cfg.publicUri}/api";

  # Substitute publicUri placeholders at build time using upstream's env.sh
  # so nginx serves the SPA straight from the store.
  webRoot =
    pkgs.runCommand "kaneo-web-configured"
      {
        env = {
          KANEO_CLIENT_URL = cfg.publicUri;
          KANEO_API_URL = kaneoApiUrl;
        };
      }
      ''
        set -euo pipefail
        web=$out/share/kaneo/web
        mkdir -p "$web"
        # --no-preserve=mode: env.sh writes temp files beside each asset.
        cp -r --no-preserve=mode ${cfg.package.web}/share/kaneo/web/. "$web/"
        cp ${cfg.package.web}/share/kaneo/web-env/{env.sh,env.awk} .
        substituteInPlace env.sh --replace-fail /usr/share/nginx/html "$web"
        substituteInPlace env.sh --replace-fail /var/lib/kaneo "$PWD/kaneo-state"
        sh env.sh
        cp -R --no-preserve=mode "$PWD/kaneo-state/html/." "$web/"
      '';
in
{
  options.services.kaneo = {
    enable = lib.mkEnableOption "the Kaneo project-management server";

    package = {
      api = lib.mkOption {
        type = lib.types.package;
        description = "Kaneo API server package.";
      };
      web = lib.mkOption {
        type = lib.types.package;
        description = "Kaneo static web frontend package.";
      };
    };

    user = lib.mkOption {
      type = lib.types.str;
      default = "kaneo";
      description = "System user the Kaneo service runs as.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "kaneo";
      description = "System group for the Kaneo service.";
    };

    publicUri = lib.mkOption {
      type = lib.types.str;
      example = "https://kaneo.example.com";
      description = "Bare origin (`scheme://host[:port]`) where users reach Kaneo.";
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      description = ''
        Upstream API environment variables. Requires `DATABASE_URL` and
        `AUTH_SECRET` or `AUTH_SECRET_FILE`. Plain values are world-readable
        in the unit file; prefer `*_FILE` where upstream supports it.
        Overrides generated defaults (`KANEO_CLIENT_URL`, `KANEO_API_URL`,
        `NODE_ENV`).
      '';
    };

    nginx = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Configure an nginx vhost in front of Kaneo.";
      };
      forceHttps = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Redirect HTTP to HTTPS and emit HSTS.";
      };
    };
  };

  config = lib.mkIf cfg.enable {
    users.users = lib.mkIf (cfg.user == "kaneo") {
      kaneo = {
        isSystemUser = true;
        inherit (cfg) group;
      };
    };
    users.groups = lib.mkIf (cfg.group == "kaneo") {
      kaneo = { };
    };

    systemd.services.kaneo-api = {
      description = "Kaneo API server";
      wantedBy = [ "multi-user.target" ];
      after = [
        "network.target"
      ]
      ++ lib.optional config.services.postgresql.enable "postgresql.service";
      serviceConfig = {
        ExecStart = "${cfg.package.api}/bin/kaneo-api";
        # WebSocket listeners linger after SIGTERM.
        KillMode = "mixed";
        TimeoutStopSec = 20;
        Restart = "on-failure";
        RestartSec = 5;
        User = cfg.user;
        Group = cfg.group;
        PrivateTmp = true;
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ProtectKernelTunables = true;
        ProtectKernelModules = true;
        ProtectKernelLogs = true;
        ProtectControlGroups = true;
        RestrictAddressFamilies = [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
          # libuv (Node) enumerates network interfaces via netlink.
          "AF_NETLINK"
        ];
        LockPersonality = true;
        RestrictRealtime = true;
        SystemCallArchitectures = "native";
      };
      environment = {
        KANEO_CLIENT_URL = cfg.publicUri;
        KANEO_API_URL = kaneoApiUrl;
        NODE_ENV = "production";
      }
      // cfg.environment;
    };

    assertions = [
      {
        assertion = publicUri != null;
        message = "services.kaneo.publicUri must be an http(s)://host[:port] origin without a path component.";
      }
      {
        assertion = !(cfg.environment ? KANEO_CLOUD);
        message = "KANEO_CLOUD must not be set for self-hosted deployments.";
      }
    ];

    warnings = lib.optional (lib.hasPrefix "http://" cfg.publicUri) "services.kaneo.publicUri uses plain HTTP; configure TLS and set nginx.forceHttps for production use.";

    services.nginx = lib.mkIf (cfg.nginx.enable && publicUri != null) {
      enable = lib.mkDefault true;
      recommendedGzipSettings = lib.mkDefault true;
      virtualHosts.${publicUri.host} = {
        # Only override listen when publicUri specifies a custom port, so
        # standard https://host setups work cleanly with enableACME/forceSSL.
        listen = lib.optionals (publicUri.port != null) (
          let
            port = lib.toIntBase10 publicUri.port;
          in
          [
            {
              addr = "0.0.0.0";
              inherit port;
            }
          ]
          ++ lib.optional config.networking.enableIPv6 {
            addr = "[::]";
            inherit port;
          }
        );
        extraConfig = ''
          # Larger header buffers for OAuth/Better-Auth session cookies.
          client_header_buffer_size 8k;
          large_client_header_buffers 4 32k;
          client_max_body_size 25m;

          add_header X-Content-Type-Options "nosniff" always;
          add_header X-Frame-Options "SAMEORIGIN" always;
          add_header X-XSS-Protection "0" always;
          add_header Referrer-Policy "strict-origin-when-cross-origin" always;
        ''
        + lib.optionalString cfg.nginx.forceHttps ''
          # HSTS only with forceHttps so plain-HTTP local setups keep working.
          add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
          if ($scheme = http) {
            return 301 https://$host$request_uri;
          }
        '';
        locations = {
          "/" = {
            root = "${webRoot}/share/kaneo/web";
            tryFiles = "$uri $uri/ /index.html";
          };

          "/api/" = {
            proxyPass = "http://127.0.0.1:${toString apiPort}";
            proxyWebsockets = true;
            # Clear client-supplied IP headers to prevent spoofing;
            # recommendedProxySettings would pass them through.
            recommendedProxySettings = false;
            extraConfig = ''
              proxy_request_buffering on;
              proxy_set_header Host $host;
              proxy_set_header X-Real-IP $remote_addr;
              proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
              proxy_set_header X-Forwarded-Proto $scheme;
              proxy_set_header CF-Connecting-IP "";
              proxy_set_header X-Kaneo-Client-IP "";
            '';
          };
        };
      };
    };
  };
}

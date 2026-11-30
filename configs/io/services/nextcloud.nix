{
  config,
  pkgs,
  utils,
  ...
}:

let

  package = pkgs.nextcloud35;
  cfg = config.services.nextcloud;
  dataDir = "${cfg.home}/data";
  mountUnit = "${utils.escapeSystemdPath dataDir}.mount";

in
{
  services = {
    onlyoffice = {
      enable = true;
      hostname = "localhost";

      securityNonceFile = config.sops.secrets.onlyoffice-nonce.path;
    };

    nextcloud = {
      inherit package;
      enable = true;
      hostName = "sky.zohar.no";
      https = true;
      database.createLocally = true;

      extraApps = with package.packages.apps; {
        inherit
          calendar
          contacts
          deck
          notes
          onlyoffice
          tasks
          user_oidc
          ;
      };
      extraAppsEnable = true;

      config = {
        dbtype = "pgsql";
      };
    };

    nginx.virtualHosts = {
      "collabora.zohar.no" = {
        forceSSL = true;
        enableACME = true;

        # extraConfig = ''
        #   reverse_proxy http://127.0.0.1:${toString config.services.onlyoffice.port} {
        #     header_up X-Forwarded-Proto https
        #   }
        # '';

        locations."/" = {
          proxyPass = "http://127.0.0.1:${toString config.services.onlyoffice.port}";
          proxyWebsockets = true;
        };
      };

      "sky.zohar.no" = {
        forceSSL = true;
        enableACME = true;
      };
    };
  };

  fileSystems.${dataDir} = {
    device = "//u503778-sub2.your-storagebox.de/u503778-sub2";
    fsType = "cifs";
    options = [
      "credentials=${config.sops.secrets.nextcloud-cifs-credentials.path}"
      "uid=nextcloud"
      "gid=nextcloud"
      "forceuid"
      "forcegid"
      "file_mode=0660"
      "dir_mode=0770"
      "vers=3.0"
      "iocharset=utf8"
      "_netdev"
      "x-systemd.automount"
      "x-systemd.idle-timeout=600"
      "nofail"
      "cache=loose"
    ];
  };

  systemd.services.phpfpm-nextcloud = {
    after = [ mountUnit ];
    requires = [ mountUnit ];
  };

  sops.secrets = {
    nextcloud-cifs-credentials = { };

    onlyoffice-nonce = {
      owner = "nginx";
    };
  };

}

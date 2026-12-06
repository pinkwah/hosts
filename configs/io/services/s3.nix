{ config, pkgs, ... }:

{
  services = {
    garage = {
      enable = true;
      package = pkgs.garage_2;

      environmentFile = config.sops.secrets.garage.path;

      settings = {
        replication_factor = 1;
        rpc_bind_addr = "[::]:3901";

        s3_api = {
          api_bind_addr = "[::]:3900";
          s3_region = "garage";
          root_domain = ".s3.zohar.no";
          public_endpoint = "https://s3.zohar.no";
          public_endpoint_path_style = false;
        };

        s3_web = {
          bind_addr = "[::]:3902";
          root_domain = ".s3web.zohar.no";
          add_host_to_metrics = true;
        };

        admin = {
          api_bind_addr = "[::]:3903";
        };
      };
    };

    nginx.virtualHosts = {
      "s3.zohar.no" = {
        useACMEHost = "zohar.no";
        locations."/" = {
          proxyPass = "http://[::]:3900";
          extraConfig = ''
            client_max_body_size 5G;
          '';
        };
      };

      "s3web.zohar.no" = {
        useACMEHost = "zohar.no";
        locations."/" = {
          proxyPass = "http://[::]:3902";
        };
      };
    };
  };

  security.acme.certs."zohar.no" = {
    domain = "zohar.no";
    extraDomainNames = [
      "*.s3.zohar.no"
      "*.s3web.zohar.no"
    ];
    dnsProvider = "cloudflare";
    credentialFiles = {
      CF_DNS_API_TOKEN_FILE = config.sops.secrets.zohar-no-acme.path;
    };
    group = "nginx";
  };

  sops.secrets = {
    zohar-no-acme = { };
    garage = { };
  };
}

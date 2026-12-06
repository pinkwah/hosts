{ config, ... }:

let

  domain = "io.hosts.zohar.no";
  subpath = "/grafana";
  http_addr = "127.0.0.1";
  http_port = 8100;

in
{
  environment.etc."alloy/config.alloy" = {
    enable = true;
    text = ''
      loki.relabel "journal" {
        forward_to = []

        rule {
          source_labels = ["__journal__systemd_unit"]
          target_label = "unit"
        }

        rule {
          source_labels = ["__journal_priority_keyword"]
          target_label = "priority"
        }

        rule {
          source_labels = ["__journal_priority"]
          target_label = "priority_number"
        }

        rule {
          source_labels = ["__journal__hostname"]
          target_label = "hostname"
        }

        rule {
          source_labels = ["__journal__pid"]
          target_label = "pid"
        }

        rule {
          source_labels = ["__journal__uid"]
          target_label = "uid"
        }

        rule {
          source_labels = ["__journal__comm"]
          target_label = "command"
        }

        rule {
          source_labels = ["__journal__transport"]
          target_label = "transport"
        }
      }

      loki.source.journal "host" {
        path = "/var/log/journal"
        max_age = "12h"
        relabel_rules = loki.relabel.journal.rules
        labels = { job = "systemd-journal" }
        forward_to = [loki.process.journal.receiver]
      }

      loki.process "journal" {
        // Drop high-volume units that rarely carry actionable signal in a
        // generic dev/ops dashboard. Tune this list to your environment.
        stage.match {
        	selector = `{unit=~"systemd-logind.service|systemd-tmpfiles-clean.service|cron.service"}`
        	action   = "drop"
        }

        // Drop low-priority entries (info / debug). Keep notice and above.
        // Adjust if you want to keep info messages.
        stage.match {
        	selector = `{priority=~"info|debug"}`
        	action   = "drop"
        }

        forward_to = [loki.write.local.receiver]
      }

      loki.write "local" {
        endpoint {
          url = "http://127.0.0.1:3100/loki/api/v1/push"
        }
      }

      prometheus.exporter.unix "local_system" {}

      prometheus.scrape "scrape_metrics" {
        targets = prometheus.exporter.unix.local_system.targets
        forward_to = [prometheus.relabel.filter_metrics.receiver]
        scrape_interval = "10s"
      }

      prometheus.relabel "filter_metrics" {
        rule {
          action = "drop"
          source_labels = ["env"]
          regex = "dev"
        }

        forward_to = [prometheus.remote_write.metrics_service.receiver]
      }

      prometheus.remote_write "metrics_service" {
        endpoint {
          url = "http://localhost:9090/api/v1/write"
        }
      }
    '';
  };

  services = {
    alloy = {
      enable = true;
    };

    loki = {
      enable = true;

      extraFlags = [ "-config.expand-env=true" ];

      configuration = {
        auth_enabled = false;

        server = {
          http_listen_port = 3100;
        };

        common = {
          ring = {
            instance_addr = "127.0.0.1";
            kvstore = {
              store = "inmemory";
            };
          };
          replication_factor = 1;
          path_prefix = "/tmp/loki";
        };

        schema_config = {
          configs = [
            {
              from = "2020-05-15";
              store = "tsdb";
              object_store = "filesystem";
              schema = "v13";
              index = {
                prefix = "index_";
                period = "24h";
              };
            }
          ];
        };

        storage_config = {
          aws = {
            s3 = "http://loki:\${LOKI_S3_SECRET}@[::]:3900/loki";
            s3forcepathstyle = true;
          };
        };
      };
    };

    grafana = {
      enable = true;

      settings = {
        database = {
          type = "postgres";
          host = "/run/postgresql";
          user = "grafana";
        };

        security = {
          secret_key = "SW2YcwTIb9zpOOhoPsMm";
        };

        server = {
          inherit http_addr http_port domain;
          enforce_domain = true;
          enable_gzip = true;
          root_url = "https://${domain}${subpath}";
          serve_from_sub_path = true;
        };
      };
    };

    tempo = {
      enable = true;

      settings = {
        stream_over_http_enabled = true;
        server = {
          http_listen_port = 3200;
          grpc_listen_port = 3201;
        };

        distributor = {
          receivers = {
            otlp = {
              protocols = {
                http.endpoint = "127.0.0.1:4318";
                grpc.endpoint = "127.0.0.1:4317";
              };
            };
          };
        };

        live_store = {
          max_trace_idle = "10s";
          max_block_duration = "5m";
          max_block_bytes = 1000000;
          shutdown_marker_dir = "/var/lib/tempo/live-store/shutdown-marker";
          wal.path = "/var/lib/tempo/live-store/traces";
        };

        backend_scheduler = {
          provider = {
            compaction = {
              compaction = {
                compaction_window = "1h";
                max_block_bytes = 100000000;
                block_retention = "1h";
                compacted_block_retention = "10m";
              };
            };
          };
        };

        storage = {
          trace = {
            backend = "local";
            block = {
              bloom_filter_false_positive = 0.05;
            };
            wal.path = "/var/lib/tempo/wal";
            local.path = "/var/lib/tempo/blocks";
            pool = {
              max_workers = 100;
              queue_depth = 10000;
            };
          };
        };

        usage_report = {
          reporting_enabled = false;
        };
      };
    };

    nginx.virtualHosts.${domain} = {
      addSSL = true;
      enableACME = true;
      locations."${subpath}/" = {
        proxyPass = "http://${http_addr}:${toString http_port}";
        proxyWebsockets = true;
        recommendedProxySettings = true;
      };
    };

    postgresql = {
      enable = true;

      ensureDatabases = [ "grafana" ];
      ensureUsers = [
        {
          name = "grafana";
          ensureDBOwnership = true;
        }
      ];
    };

    prometheus = {
      enable = true;

      extraFlags = [ "--web.enable-remote-write-receiver" ];
    };
  };

  sops.secrets = {
    grafana-env-file = {
      restartUnits = [ "grafana.service" ];
    };

    loki-env = { };
  };

  systemd.services = {
    alloy = {
      requiredBy = [ "prometheus.service" ];
      serviceConfig = {
        SupplementaryGroups = "adm systemd-journal";
      };
    };

    loki = {
      serviceConfig = {
        EnvironmentFile = config.sops.secrets.loki-env.path;
      };
    };

    grafana = {
      environment = {
        GF_AUTH_GENERIC_OAUTH_ENABLED = "true";
        GF_AUTH_GENERIC_OAUTH_NAME = "authentik";
        GF_AUTH_GENERIC_OAUTH_CLIENT_ID = "IuwIngVU9WTu8aMURLplrD2ji3ReBjUIrrAbXPaJ";
        GF_AUTH_GENERIC_OAUTH_SCOPES = "openid profile email entitlements";
        GF_AUTH_GENERIC_OAUTH_AUTH_URL = "https://auth.zohar.no/application/o/authorize/";
        GF_AUTH_GENERIC_OAUTH_TOKEN_URL = "https://auth.zohar.no/application/o/token/";
        GF_AUTH_GENERIC_OAUTH_API_URL = "https://auth.zohar.no/application/o/userinfo/";
        GF_AUTH_SIGNOUT_REDIRECT_URL = "https://auth.zohar.no/application/o/grafana/end-session/";
        GF_AUTH_OAUTH_AUTO_LOGIN = "true";
        GF_AUTH_GENERIC_OAUTH_ROLE_ATTRIBUTE_PATH = "contains(entitlements[*], 'Grafana Admins') && 'Admin' || contains(entitlements[*], 'Grafana Editors') && 'Editor' || 'Viewer'";
      };
      serviceConfig = {
        EnvironmentFile = config.sops.secrets.grafana-env-file.path;
      };
    };
  };
}

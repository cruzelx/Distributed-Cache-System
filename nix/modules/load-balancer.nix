# nginx in front of the two masters, with the same routing as
# nginx/conf.d/nginx.conf. Only Docker's DNS resolver is gone: the machines have
# fixed addresses, so nginx can look the masters up once, when it starts.
{ config, lib, ... }:
let
  cfg = config.services.kv-load-balancer;
  inherit (lib) mkOption types;

  upstream = name: standbyOptions: ''
    upstream ${name} {
      zone ${name} 64k;
      server ${cfg.primary} max_fails=20 fail_timeout=5s;
      server ${cfg.standby} ${standbyOptions};
      keepalive 256;
      keepalive_timeout 50s;
      keepalive_requests 10000;
    }
  '';
in
{
  options.services.kv-load-balancer = {
    enable = lib.mkEnableOption "nginx in front of the masters";
    port = mkOption {
      type = types.port;
      default = 3000;
    };
    primary = mkOption {
      type = types.str;
      description = "host:port of the master that gets the writes.";
    };
    standby = mkOption {
      type = types.str;
      description = "host:port of the master that gets writes only when the primary is down.";
    };
  };

  config = lib.mkIf cfg.enable {
    services.nginx = {
      enable = true;
      workerProcesses = "auto";
      appendConfig = "worker_rlimit_nofile 65535;";
      eventsConfig = "worker_connections 8192;";
      httpConfig = ''
        keepalive_timeout 75s;
        keepalive_requests 1000;

        proxy_http_version 1.1;
        proxy_set_header Connection "";

        ${upstream "masters_write" "backup"}
        ${upstream "masters_read" "max_fails=20 fail_timeout=5s"}

        # GETs and bulk-get POSTs may go to either master; the rest are writes.
        map "$request_method$request_uri" $upstream_pool {
          ~^POST/data/bulk/get  masters_read;
          ~^GET                 masters_read;
          default               masters_write;
        }

        server {
          listen ${toString cfg.port} backlog=4096;
          location / {
            proxy_pass            http://$upstream_pool;
            proxy_connect_timeout 2s;
            proxy_read_timeout    15s;
            proxy_next_upstream   error timeout;
          }
        }
      '';
    };
  };
}

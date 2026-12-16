# One coordinator (master) as a systemd service.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.kv-master;
  inherit (lib) mkOption types;
in
{
  options.services.kv-master = {
    enable = lib.mkEnableOption "a coordinator of the distributed cache";
    package = mkOption {
      type = types.package;
      default = (import ../packages.nix { inherit pkgs; }).kv-master;
      defaultText = "kv-master from this flake";
    };
    port = mkOption {
      type = types.port;
      default = 8000;
    };
    role = mkOption {
      type = types.enum [
        "primary"
        "standby"
      ];
    };
    peer = mkOption {
      type = types.str;
      description = "host:port of the other master.";
    };
    auxServers = mkOption {
      type = types.listOf types.str;
      description = "host:port of every aux node, spelled exactly as it registers itself.";
    };
    replicationFactor = mkOption {
      type = types.ints.positive;
      default = 2;
    };
  };

  config = lib.mkIf cfg.enable {
    # The server writes its backup to this hardcoded directory.
    systemd.tmpfiles.rules = [ "d /data 0755 root root -" ];

    # Not started at boot: the start order across machines matters, so whoever
    # runs the cluster starts it. Not restarted either, so a killed node stays down.
    systemd.services.kv-master = {
      description = "Distributed cache coordinator";
      after = [ "network.target" ];
      environment = {
        ROLE = cfg.role;
        PORT = toString cfg.port;
        AUX_SERVERS = lib.concatStringsSep "," cfg.auxServers;
        REPLICATION_FACTOR = toString cfg.replicationFactor;
        # As in docker-compose.yml, each role learns about its peer differently.
        ${if cfg.role == "primary" then "STANDBY_SERVER" else "PRIMARY_MASTER"} = cfg.peer;
      };
      serviceConfig = {
        ExecStart = lib.getExe cfg.package;
        Restart = "no";
      };
    };
  };
}

# One in-memory storage node (aux) as a systemd service.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.kv-auxiliary;
  inherit (lib) mkOption types;
in
{
  options.services.kv-auxiliary = {
    enable = lib.mkEnableOption "a storage node of the distributed cache";
    package = mkOption {
      type = types.package;
      default = (import ../packages.nix { inherit pkgs; }).kv-auxiliary;
      defaultText = "kv-auxiliary from this flake";
    };
    id = mkOption {
      type = types.str;
      default = config.networking.hostName;
      defaultText = "the host name";
      description = "The masters reach this node at id:port, so the id must resolve.";
    };
    port = mkOption { type = types.port; };
    masterServer = mkOption {
      type = types.str;
      description = "host:port the node registers with, normally the load balancer.";
    };
    lruCapacity = mkOption {
      type = types.ints.positive;
      # Far more keys than any test writes, so an eviction never looks like a loss.
      default = 100000;
    };
  };

  config = lib.mkIf cfg.enable {
    # The server saves its cache to this hardcoded directory.
    systemd.tmpfiles.rules = [ "d /data 0755 root root -" ];

    # Not started at boot, and not restarted when killed; see master.nix.
    systemd.services.kv-auxiliary = {
      description = "Distributed cache storage node";
      after = [ "network.target" ];
      environment = {
        ID = cfg.id;
        PORT = toString cfg.port;
        MASTER_SERVER = cfg.masterServer;
        LRU_CAPACITY = toString cfg.lruCapacity;
      };
      serviceConfig = {
        ExecStart = lib.getExe cfg.package;
        Restart = "no";
      };
    };
  };
}

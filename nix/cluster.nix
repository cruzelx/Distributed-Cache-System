# The six machines every test runs on: two masters, three aux nodes, and control,
# which runs nginx and the test client.
{ lib, ... }:
let
  # Each aux node's name and port appear only here, because the masters must know
  # it by exactly the host:port it registers with.
  auxPorts = {
    aux1 = 3001;
    aux2 = 3002;
    aux3 = 3003;
  };
  auxServers = lib.mapAttrsToList (name: port: "${name}:${toString port}") auxPorts;

  auxNode = _name: port: {
    services.kv-auxiliary = {
      enable = true;
      inherit port;
      masterServer = "control:3000";
    };
  };
in
{
  defaults = {
    imports = [
      ./modules/master.nix
      ./modules/auxiliary.nix
      ./modules/load-balancer.nix
    ];

    # One address per machine. With IPv6 on, names resolve to IPv6 first, and a
    # fault that blocks only IPv4 would silently block nothing.
    networking.enableIPv6 = false;
    networking.interfaces.eth1.ipv6.addresses = lib.mkForce [ ];
    networking.primaryIPv6Address = lib.mkForce "";

    # The NixOS firewall accepts open ports before any rule Jepsen appends, so
    # with it on a network partition would also silently block nothing.
    networking.firewall.enable = false;
  };

  nodes = lib.mapAttrs auxNode auxPorts // {
    master1.services.kv-master = {
      enable = true;
      role = "primary";
      peer = "master2:8000";
      inherit auxServers;
    };
    master2.services.kv-master = {
      enable = true;
      role = "standby";
      peer = "master1:8000";
      inherit auxServers;
    };
    control.services.kv-load-balancer = {
      enable = true;
      primary = "master1:8000";
      standby = "master2:8000";
    };
  };
}

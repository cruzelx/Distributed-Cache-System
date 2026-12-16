# Smoke test: the cluster forms, serves reads and writes, and both masters know
# all three aux nodes.
{
  name = "cluster";
  imports = [ ../cluster.nix ];
  testScript = builtins.readFile ./cluster.py;
}

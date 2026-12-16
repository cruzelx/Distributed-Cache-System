{
  description = "Fault-injection tests for the distributed cache, on NixOS VMs";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;

      # The Mac runs the tests; the Linux packages go inside the VMs.
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (pkgs: import ./nix/packages.nix { inherit pkgs; });

      nixosModules = {
        master = ./nix/modules/master.nix;
        auxiliary = ./nix/modules/auxiliary.nix;
        load-balancer = ./nix/modules/load-balancer.nix;
      };

      checks = forAllSystems (pkgs: {
        cluster = pkgs.testers.runNixOSTest ./nix/tests/cluster.nix;
      });

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShell {
          packages = [
            pkgs.go
            pkgs.jdk21
            pkgs.leiningen
            pkgs.gnuplot
          ];
          # go.work is gitignored, so always build each module on its own.
          env.GOWORK = "off";
        };
      });

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}

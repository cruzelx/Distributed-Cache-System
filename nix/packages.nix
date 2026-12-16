# The two store binaries, built the way their Dockerfiles build them.
{ pkgs }:
let
  inherit (pkgs) lib;

  buildServer =
    {
      name,
      dir,
      vendorHash,
      skipTests ? [ ],
    }:
    pkgs.buildGoModule {
      pname = "kv-${name}";
      version = "0-unstable";

      # Only Go sources, so editing docs or tests elsewhere does not rebuild this.
      src = lib.fileset.toSource {
        root = dir;
        fileset = lib.fileset.unions [
          (lib.fileset.fileFilter (file: file.hasExt "go") dir)
          (dir + "/go.mod")
          (dir + "/go.sum")
        ];
      };
      inherit vendorHash;

      env = {
        CGO_ENABLED = 0;
        GOWORK = "off";
      };

      checkFlags = lib.optional (skipTests != [ ]) "-skip=^(${lib.concatStringsSep "|" skipTests})$";

      meta.mainProgram = name;
    };
in
{
  kv-master = buildServer {
    name = "master";
    dir = ../master;
    vendorHash = "sha256-pb0zjK6i4eAJpFxe5yPcFSDWKxyxq7avsJjLufY7YL8=";
    # A benchmark that hashes 10 million keys; too heavy for a small build VM.
    skipTests = [ "TestHashRing_Performance" ];
  };

  kv-auxiliary = buildServer {
    name = "auxiliary";
    dir = ../auxiliary;
    vendorHash = "sha256-frvJgL8Fb0sBK3tM6qIGw0AenOvLNVgwy4HRXk8A+mY=";
  };
}

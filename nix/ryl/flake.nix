# ryl isn't in Flox's catalog, so this recipe lets a Flox environment install its official release.
# To update it, change the version and copy the new hashes from the release's SHA256SUMS file. Then
# push, and use the new commit in the `ryl.flake` line of .flox/env/manifest.toml.
{
  description = "ryl, a YAML checker, from its official release";

  # A fixed commit, so there is no flake.lock to keep up to date.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/1e69be93f90631933f1b6cb823bc985c152d2575";

  outputs =
    { nixpkgs, ... }:
    let
      version = "0.22.0";
      releases = {
        aarch64-darwin = {
          target = "aarch64-apple-darwin";
          sha256 = "512051556cc92b3bfcb21c434072dcb3de7088af4982439ff0cce7888819f501";
        };
        aarch64-linux = {
          target = "aarch64-unknown-linux-musl";
          sha256 = "e2756acb29fac8a1963ef6477f557d31bd9b6a1fb0d745dcb2c5c24714e20910";
        };
        x86_64-linux = {
          target = "x86_64-unknown-linux-musl";
          sha256 = "43625dd5c968b2c08e875a8121b2c441bd5059414d8d1fbe8d791cf6bfde402c";
        };
      };
      package =
        system: release:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.stdenvNoCC.mkDerivation {
            pname = "ryl";
            inherit version;
            src = pkgs.fetchurl {
              url = "https://github.com/owenlamont/ryl/releases/download/v${version}/ryl-${release.target}.tar.gz";
              inherit (release) sha256;
            };
            sourceRoot = ".";
            installPhase = "install -Dm755 $(find . -name ryl -type f) $out/bin/ryl";
            meta.mainProgram = "ryl";
          };
        };
    in
    {
      packages = builtins.mapAttrs package releases;
    };
}

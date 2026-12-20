{
  description = "loom-lab: R&D workspace for fast reactive Loom engines and comemo profiling";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs?ref=nixos-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      supportedSystems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
      forEachSystem = f: nixpkgs.lib.genAttrs supportedSystems (system: f (import nixpkgs { inherit system; }));
    in
    {
      devShells = forEachSystem (pkgs: {
        default = pkgs.mkShell {
          packages = [
            pkgs.typst
            pkgs.gawk
            pkgs.jq
            pkgs.zstd
            pkgs.hyperfine
            pkgs.ripgrep
            (pkgs.python3.withPackages (ps: [
              ps.numpy
              ps.matplotlib
            ]))
          ];
        };
      });
    };
}

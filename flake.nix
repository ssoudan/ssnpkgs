{
  description = "Personal Nix packages repository";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      inherit (nixpkgs) lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      packages = forAllSystems (
        pkgs:
        lib.filterAttrs (_: pkg: lib.meta.availableOn pkgs.stdenv.hostPlatform pkg) (
          import ./pkgs { inherit pkgs; }
        )
      );

      apps = forAllSystems (
        pkgs:
        lib.mapAttrs
          (_: pkg: {
            type = "app";
            program = lib.getExe pkg;
          })
          (
            lib.filterAttrs (
              _: pkg: pkg ? meta && pkg.meta ? mainProgram
            ) self.packages.${pkgs.stdenv.hostPlatform.system}
          )
      );

      overlays.default = _final: prev: import ./pkgs { pkgs = prev; };

      formatter = forAllSystems (pkgs: pkgs.nixfmt);

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShellNoCC {
          packages = [
            pkgs.deadnix
            pkgs.nix-update
            pkgs.nixfmt
            pkgs.statix
          ];
        };
      });

      checks = forAllSystems (pkgs: {
        formatting = pkgs.runCommand "check-formatting" { nativeBuildInputs = [ pkgs.nixfmt ]; } ''
          find ${self} -name '*.nix' -exec nixfmt --check {} +
          touch $out
        '';

        statix = pkgs.runCommand "check-statix" { nativeBuildInputs = [ pkgs.statix ]; } ''
          statix check ${self}
          touch $out
        '';

        deadnix = pkgs.runCommand "check-deadnix" { nativeBuildInputs = [ pkgs.deadnix ]; } ''
          deadnix --fail ${self}
          touch $out
        '';
      });
    };
}

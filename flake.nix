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
        "aarch64-darwin"
      ];
      unfreePackages = [ "antigravity-cli" ];
      pkgsBySystem = lib.genAttrs systems (
        system:
        import nixpkgs {
          inherit system;
          config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) unfreePackages;
        }
      );
      forAllSystems = f: lib.genAttrs systems (system: f pkgsBySystem.${system});
      antigravityCliOverlay =
        _final: prev:
        let
          pkg = prev.callPackage ./pkgs/by-name/an/antigravity-cli/package.nix { };
        in
        {
          antigravity-cli =
            if prev ? antigravity-cli && lib.versionAtLeast prev.antigravity-cli.version pkg.version then
              prev.antigravity-cli
            else
              pkg;
        };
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

      overlays = {
        antigravity-cli = antigravityCliOverlay;
        default = final: prev: (import ./pkgs { pkgs = prev; }) // (antigravityCliOverlay final prev);
      };

      formatter = forAllSystems (pkgs: pkgs.nixfmt);

      devShells = forAllSystems (pkgs: {
        default = pkgs.mkShellNoCC {
          packages = [
            pkgs.curl
            pkgs.deadnix
            pkgs.jq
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

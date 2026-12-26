{
  description = "Nix packages and NixOS module for self-hosting Kaneo";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    kaneo.url = "github:usekaneo/kaneo/v2.53.0";
    kaneo.flake = false;
  };

  outputs =
    {
      self,
      nixpkgs,
      kaneo,
    }:
    let
      inherit (nixpkgs) lib;
      forAllSystems =
        f:
        lib.genAttrs [
          "x86_64-linux"
          "aarch64-linux"
        ] (system: f nixpkgs.legacyPackages.${system});

      kaneoVersion = (builtins.fromJSON (builtins.readFile "${kaneo}/package.json")).version;
      x86Pkgs = nixpkgs.legacyPackages.x86_64-linux;
    in
    {
      packages = forAllSystems (
        pkgs:
        let
          kaneo-pnpm-deps = pkgs.callPackage ./nix/packages/pnpm-deps.nix {
            inherit kaneo;
          };

          # Narrow pnpmConfigHook's patchShebangs from all ~75k files in
          # node_modules/{*,.*} to just root/workspace .bin directories.
          pnpmConfigHook = pkgs.pnpmConfigHook.overrideAttrs (old: {
            buildCommand = old.buildCommand + ''
              substituteInPlace $out/nix-support/setup-hook \
                --replace-fail 'patchShebangs node_modules/{*,.*}' \
                  'for d in node_modules/.bin {apps,packages}/*/node_modules/.bin; do if [ -d "$d" ]; then patchShebangs "$d"; fi; done'
            '';
          });
        in
        {
          inherit kaneo-pnpm-deps;

          kaneo-api = pkgs.callPackage ./nix/packages/api.nix {
            inherit kaneo kaneo-pnpm-deps pnpmConfigHook;
            version = kaneoVersion;
          };
          kaneo-web = pkgs.callPackage ./nix/packages/web.nix {
            inherit kaneo kaneo-pnpm-deps pnpmConfigHook;
            version = kaneoVersion;
          };

          kaneo-update = pkgs.callPackage ./nix/packages/update-kaneo.nix { };
        }
      );

      apps.x86_64-linux.demo-vm = {
        type = "app";
        meta.description = "Run a local Kaneo demo VM";
        program = lib.getExe (
          x86Pkgs.writeShellScriptBin "demo-vm" ''
            exec ${self.nixosConfigurations.demo-vm.config.system.build.vm}/bin/run-nixos-vm \
              -display none -serial stdio -monitor none
          ''
        );
      };

      nixosModules.default =
        { pkgs, lib, ... }:
        let
          p = self.packages.${pkgs.stdenv.hostPlatform.system};
        in
        {
          imports = [ ./nix/modules/kaneo.nix ];
          services.kaneo.package = {
            api = lib.mkDefault p.kaneo-api;
            web = lib.mkDefault p.kaneo-web;
          };
        };

      nixosConfigurations.demo-vm = lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          self.nixosModules.default
          ./nix/tests/vm.nix
        ];
      };

      checks.x86_64-linux.kaneo-vm-test = x86Pkgs.testers.nixosTest (
        import ./nix/tests/vm-test.nix { inherit self; }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt-tree);
    };
}

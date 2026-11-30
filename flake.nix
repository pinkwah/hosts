{
  description = "Configurations for my hosts";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    # nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";

    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    hcloud-upload-image = {
      url = "github:apricote/hcloud-upload-image";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    katalog = {
      url = "git+ssh://git@github.com/pinkwah/katalog";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    inputs@{
      self,
      flake-parts,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } (
      {
        ...
      }:
      {
        systems = [ "x86_64-linux" ];
        imports = [ inputs.treefmt-nix.flakeModule ];

        perSystem =
          { pkgs, ... }:
          {
            devShells.default = pkgs.mkShell {
              packages = with pkgs; [
                just
                # nh
                # nixos-rebuild-ng
                nixos-generators
                # hcloud
                ssh-to-age
                zstd

                # inputs.hcloud-upload-image.packages.${system}.default
                deploy-rs
              ];

              shellHook = ''
                just --list
              '';
            };

            treefmt = {
              projectRootFile = "flake.nix";

              programs = {
                nixfmt.enable = true;
                deadnix.enable = true;
                shellcheck.enable = true;
              };
            };
          };

        flake = {
          nixosConfigurations = {
            phobos = import ./configs/phobos { inherit self inputs; };
            io = import ./configs/io { inherit self inputs; };
          };

          nixosModules.default = {

          };

          deploy.nodes.phobos = {
            hostname = "phobos.tail0f913d.ts.net";
            profiles.system = {
              sshUser = "root";
              user = "root";
              path = inputs.deploy-rs.lib.x86_64-linux.activate.nixos self.nixosConfigurations.phobos;
            };
          };

          deploy.nodes.io = {
            hostname = "io.tail0f913d.ts.net";
            profiles.system = {
              sshUser = "root";
              user = "root";
              path = inputs.deploy-rs.lib.x86_64-linux.activate.nixos self.nixosConfigurations.io;
            };
          };

          checks = builtins.mapAttrs (
            _system: deployLib: deployLib.deployChecks self.deploy
          ) inputs.deploy-rs.lib;
        };
      }
    );
}

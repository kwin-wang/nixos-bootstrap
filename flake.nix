{
  description = "Generic NixOS bare-metal / cloud VPS bootstrapper (nixos-anywhere + disko)";

  nixConfig = {
    substituters = [
      "https://cache.nixos.org"
      "https://mirrors.ustc.edu.cn/nix-channels/store"
    ];
  };

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-25.11";

    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Per-invocation target parameters (hostName, disk, swapSize, sshAuthorizedKeys).
    # Override at build time with: --override-input target path:/tmp/...
    target = {
      url = "path:./target-default";
      flake = false;
    };
  };

  outputs = {
    self,
    nixpkgs,
    disko,
    target,
  }: let
    targetConfig = import target;
    lib = nixpkgs.lib;

    mkBootstrapSystem = extraModules:
      lib.nixosSystem {
        system = "x86_64-linux";
        specialArgs = {
          inherit targetConfig;
        };
        modules =
          [
            disko.nixosModules.disko
            ./profiles/common.nix
          ]
          ++ extraModules;
      };

    forToolSystems = lib.genAttrs [
      "aarch64-darwin"
      "x86_64-darwin"
      "x86_64-linux"
    ];
  in {
    nixosConfigurations = {
      # Alibaba Cloud ECS (UEFI KVM, USTC mirror, preserves Workbench passwordless access)
      aliyun-ecs = mkBootstrapSystem [
        ./profiles/aliyun-ecs.nix
        ./modules/disko-uefi.nix
      ];

      # Generic overseas KVM VPS (BIOS + UEFI hybrid GPT boot, official cache, BBR)
      generic-vps = mkBootstrapSystem [
        ./profiles/generic-vps.nix
        ./modules/disko-hybrid.nix
      ];

      # Generic overseas KVM VPS (pure UEFI GPT boot, official cache, BBR)
      generic-vps-uefi = mkBootstrapSystem [
        ./profiles/generic-vps.nix
        ./modules/disko-uefi.nix
        {
          boot.loader.grub.device = lib.mkForce "nodev";
        }
      ];
    };

    formatter = forToolSystems (system: nixpkgs.legacyPackages.${system}.alejandra);
  };
}

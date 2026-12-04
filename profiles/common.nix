# Minimal NixOS foundation shared by all bootstrap profiles.
# Intentionally lean: gets the host online with SSH, Flakes, swap, and recovery
# console so your main nix-config repository can take over afterward.
{
  lib,
  modulesPath,
  pkgs,
  targetConfig,
  ...
}: {
  imports = [
    "${modulesPath}/profiles/qemu-guest.nix"
  ];

  networking.hostName = targetConfig.hostName or "nixos";

  boot = {
    initrd.availableKernelModules = [
      "virtio_pci"
      "virtio_blk"
      "virtio_scsi"
      "virtio_net"
      "ahci"
      "xhci_pci"
      "sd_mod"
      "nvme"
    ];

    # Keep cloud provider VNC / serial console working for recovery.
    kernelParams = [
      "console=tty0"
      "console=ttyS0,115200n8"
    ];
  };

  # Match any Ethernet NIC via systemd-networkd DHCP so predictable interface
  # renaming (eth0 -> ens3 / enp0s*) never drops connectivity.
  networking = {
    useNetworkd = true;
    useDHCP = false;
    firewall.enable = lib.mkDefault true;
  };
  systemd.network = {
    enable = true;
    networks."10-wan" = {
      matchConfig.Type = "ether";
      networkConfig.DHCP = "yes";
      dhcpV4Config = {
        UseRoutes = true;
        UseDNS = true;
      };
    };
  };
  services.resolved.enable = true;
  services.timesyncd.enable = true;

  # Declarative SSH-key-only root access until nix-config takes over.
  users.mutableUsers = false;
  users.users.root.openssh.authorizedKeys.keys = targetConfig.sshAuthorizedKeys or [];

  services.openssh = {
    enable = true;
    openFirewall = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
    };
  };

  # Compress memory pages on small-RAM VPS instances alongside physical swap.
  zramSwap.enable = lib.mkDefault true;

  nix = {
    settings = {
      experimental-features = [
        "nix-command"
        "flakes"
      ];
      trusted-users = ["root"];
      auto-optimise-store = true;
    };
    gc = {
      automatic = lib.mkDefault true;
      dates = lib.mkDefault "weekly";
      options = lib.mkDefault "--delete-older-than 7d";
    };
  };

  environment.systemPackages = with pkgs; [
    vim
    git
    curl
    wget
    htop
    ripgrep
    jq
    tmux
    dnsutils
    lsof
    mtr
    ncdu
  ];
  environment.variables.EDITOR = "vim";

  system.stateVersion = "25.11";
}

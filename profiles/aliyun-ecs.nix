# Alibaba Cloud ECS profile (UEFI KVM + USTC mirror + Workbench preservation).
{lib, ...}: {
  imports = [
    ../modules/aliyun-workbench.nix
  ];

  # Install UEFI GRUB to the removable fallback path (EFI/BOOT/BOOTX64.EFI)
  # so host migrations or NVRAM resets never break boot.
  boot.loader = {
    efi.canTouchEfiVariables = false;
    grub = {
      enable = true;
      efiSupport = true;
      efiInstallAsRemovable = true;
      device = "nodev";
      extraConfig = ''
        serial --speed=115200 --unit=0 --word=8 --parity=no --stop=1
        terminal_input serial console
        terminal_output serial console
      '';
    };
  };

  nix.settings.substituters = lib.mkBefore [
    "https://mirrors.ustc.edu.cn/nix-channels/store"
  ];

  time.timeZone = "Asia/Shanghai";
}

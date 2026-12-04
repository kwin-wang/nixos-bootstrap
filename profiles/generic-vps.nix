# Generic overseas KVM VPS profile (BIOS + UEFI hybrid boot, official cache, BBR).
{
  lib,
  targetConfig,
  ...
}: {
  # Install both BIOS GRUB (on disk MBR/EF02) and UEFI GRUB fallback
  # (EFI/BOOT/BOOTX64.EFI) so both legacy-BIOS and UEFI VPS instances boot.
  boot.loader = {
    efi.canTouchEfiVariables = false;
    grub = {
      enable = true;
      efiSupport = true;
      efiInstallAsRemovable = true;
      device = lib.mkDefault (targetConfig.disk or "/dev/vda");
      extraConfig = ''
        serial --speed=115200 --unit=0 --word=8 --parity=no --stop=1
        terminal_input serial console
        terminal_output serial console
      '';
    };
  };

  boot.kernel.sysctl = {
    "net.core.default_qdisc" = "fq";
    "net.ipv4.tcp_congestion_control" = "bbr";
  };

  time.timeZone = lib.mkDefault "UTC";
}

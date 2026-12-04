# Parameterized single-disk GPT hybrid layout (BIOS EF02 + UEFI ESP + optional swap + ext4 root).
# Compatible with both legacy BIOS and UEFI KVM VPS providers.
{
  lib,
  targetConfig,
  ...
}: let
  disk = targetConfig.disk or "/dev/vda";
  swapSize = targetConfig.swapSize or "2G";
  hasSwap = swapSize != "" && swapSize != "0" && swapSize != "none";
in {
  disko.devices = {
    disk.main = {
      type = "disk";
      device = disk;
      content = {
        type = "gpt";
        partitions =
          {
            boot = {
              priority = 1;
              size = "1M";
              type = "EF02";
            };
            ESP = {
              priority = 2;
              size = "512M";
              type = "EF00";
              content = {
                type = "filesystem";
                format = "vfat";
                mountpoint = "/boot";
                mountOptions = ["umask=0077"];
              };
            };
          }
          // lib.optionalAttrs hasSwap {
            swap = {
              priority = 3;
              size = swapSize;
              content = {
                type = "swap";
              };
            };
          }
          // {
            root = {
              priority = 4;
              size = "100%";
              content = {
                type = "filesystem";
                format = "ext4";
                mountpoint = "/";
              };
            };
          };
      };
    };
  };
}

# Parameterized single-disk GPT UEFI layout (ESP + optional swap + ext4 root).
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
            ESP = {
              priority = 1;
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
              priority = 2;
              size = swapSize;
              content = {
                type = "swap";
              };
            };
          }
          // {
            root = {
              priority = 3;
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

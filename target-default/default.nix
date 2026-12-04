# Default placeholder target configuration.
# Override at build/bootstrap time via `--override-input target path:/tmp/...`
# so host-specific values (hostname, disk, swap, SSH keys) never dirty this repo.
{
  hostName = "nixos";
  disk = "/dev/vda";
  swapSize = "2G";
  sshAuthorizedKeys = [];
}

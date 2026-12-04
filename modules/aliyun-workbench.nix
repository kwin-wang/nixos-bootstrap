# Alibaba Cloud Workbench & Cloud Assistant (aliyun-service) module.
#
# Preserves passwordless `workbench exec --auth-type none` on NixOS by:
# 1. Packaging the statically linked `ecs_config_instance_connect` binary and
#    staging it under root-owned 0755 /run/ecs-instance-connect before sshd starts
#    (OpenSSH rejects group-writable /nix/store in AuthorizedKeysCommand paths).
# 2. Packaging the statically linked `aliyun-service` daemon and seeding its
#    writable state tree under /usr/local/share/aliyun-assist/.
{
  lib,
  pkgs,
  ...
}: let
  assistVersion = "2.2.4.1097";

  ecsInstanceConnect = pkgs.stdenvNoCC.mkDerivation {
    pname = "ecs-config-instance-connect";
    version = "1.27";
    src = pkgs.fetchurl {
      url = "https://aliyun-client-assist-cn-hangzhou.oss-cn-hangzhou.aliyuncs.com/plugins/config_ecs_instance_connect/linux/x64/config_ecs_instance_connect_1.27.zip";
      hash = "sha256-R5libiC0j+kC7wMP2FEJwvaKyqsxG9PX5bEHXN0P3iY=";
    };
    nativeBuildInputs = [pkgs.unzip];
    dontUnpack = true;
    installPhase = ''
      mkdir -p $out/bin
      unzip -j "$src" ecs_config_instance_connect -d $out/bin
      chmod 0755 $out/bin/ecs_config_instance_connect
    '';
  };

  aliyunAssist = pkgs.stdenvNoCC.mkDerivation {
    pname = "aliyun-assist";
    version = assistVersion;
    src = pkgs.fetchurl {
      url = "https://aliyun-client-assist-cn-hangzhou.oss-cn-hangzhou.aliyuncs.com/linux/aliyun_assist_${assistVersion}.deb";
      hash = "sha256-C5oYqVImf+vVQxm+bvN5Sg7g+aZZqNqK9arhS+a2F6U=";
    };
    nativeBuildInputs = [pkgs.dpkg];
    dontUnpack = true;
    installPhase = ''
      mkdir -p work $out/share/aliyun-assist
      dpkg-deb -x "$src" work
      cp -r work/usr/local/share/aliyun-assist/. $out/share/aliyun-assist/
    '';
  };

  instanceConnectRuntimePath = "/run/ecs-instance-connect/ecs_config_instance_connect";
in {
  systemd.services.sshd.preStart = lib.mkBefore ''
    ${pkgs.coreutils}/bin/install -d -m 0755 -o root -g root /run/ecs-instance-connect
    ${pkgs.coreutils}/bin/install -m 0755 -o root -g root ${ecsInstanceConnect}/bin/ecs_config_instance_connect ${instanceConnectRuntimePath}
  '';

  services.openssh.extraConfig = ''
    AuthorizedKeysCommand ${instanceConnectRuntimePath} --uid %U
    AuthorizedKeysCommandUser nobody
  '';

  systemd.services.aliyun = {
    description = "Aliyun Assist";
    after = ["network-online.target"];
    wants = ["network-online.target"];
    wantedBy = ["multi-user.target"];

    path = with pkgs; [
      bash
      coreutils
      findutils
      gawk
      gnugrep
      gnused
      iproute2
      openssh
      procps
      systemd
      util-linux
    ];

    preStart = ''
      base=/usr/local/share/aliyun-assist
      ver="${assistVersion}"
      mkdir -p "$base/cache" "$base/config" "$base/plugin" "$base/work"
      if [ ! -x "$base/$ver/aliyun-service" ]; then
        rm -rf "$base/$ver"
        cp -a "${aliyunAssist}/share/aliyun-assist/$ver" "$base/$ver"
        chmod -R u+w "$base/$ver"
        chmod 0755 "$base/$ver/aliyun-service" "$base/$ver/acs-plugin-manager" "$base/$ver/aliyun_assist_update" "$base/$ver/aliyun_installer"
      fi
      printf '%s\n' "$ver" > "$base/version"
      ln -sfn "$ver/aliyun-service" "$base/aliyun-service.symlink"
    '';

    serviceConfig = {
      ExecStart = "/usr/local/share/aliyun-assist/aliyun-service.symlink";
      Restart = "on-failure";
      RestartSec = 30;
      KillMode = "process";
    };
  };
}

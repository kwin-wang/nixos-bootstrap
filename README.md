# nixos-bootstrap

通用、无状态的远程裸机 / 云 VPS 引导工具：基于 `kexec` + `disko` + `nix copy` + `nixos-install`，将任意运行 Debian / Ubuntu 等系统的远程主机一键改造成干净、精简的 **NixOS 25.11** 基础底座。

改造完成后，主机已具备 SSH 公钥登录、Flakes、Swap/zram、串口救砖终端（阿里云主机还可保留免密 Workbench），随后即可交由你的主配置仓库（例如 `nix-config`）接管日常声明式运维。

## 设计原则

- **零主机绑定、零隐私入库**：本仓库不存放任何具体主机名、IP 地址、实例 ID 或个人 SSH 公钥；每次执行时通过 `--override-input target` 动态注入目标参数，仓库永远保持干净。
- **多云 / 国内外通吃**：
  | Profile | 适用场景 | 引导与分区 | 缓存与网络特性 |
  | :--- | :--- | :--- | :--- |
  | `aliyun-ecs` | 阿里云 ECS（UEFI KVM） | UEFI GPT（`512M ESP` + 可选 Swap + `ext4 /`），GRUB removable fallback + `ttyS0` 串口 | 中科大镜像优先、时区 `Asia/Shanghai`、**保留免密 Workbench / 云助手** |
  | `generic-vps` | 海外通用 KVM VPS（BIOS / UEFI 未知） | **BIOS + UEFI 混合 GPT**（`1M EF02` + `512M ESP` + 可选 Swap + `ext4 /`） | 官方 `cache.nixos.org`、时区 `UTC`、开启 TCP BBR、`systemd-networkd` DHCP |
  | `generic-vps-uefi` | 海外纯 UEFI KVM VPS | UEFI GPT（`512M ESP` + 可选 Swap + `ext4 /`） | 同 `generic-vps` |
- **Apple Silicon 友好**：在本地 `linux/amd64` Docker 容器（兼容 Kiri / OrbStack / Docker Desktop）中预构建 `x86_64-linux` 系统闭包并缓存，再向目标机推送，彻底避开小内存 VPS 构建 OOM 问题。
- **不向容器暴露个人私钥**：部署期间临时生成一次性 Ed25519 密钥注入目标机，完成后立即销毁；新装好的 NixOS 仅授权你显式指定的 SSH 公钥。

## 环境要求

- 本地机器安装 `just`、`ssh`、Docker（需开启 `linux/amd64` 支持）。
- 可选：1Password CLI（`op`），用于 `--op-key` 自动读取公钥。
- 目标主机已可通过 `root` SSH 访问（**重装前强烈建议先在云控制台打系统盘快照兜底**）。

## 快速上手

### 1. 只读探测目标主机（推荐先跑）

查看目标主机的架构、BIOS/UEFI 引导模式、主盘设备名（`/dev/vda` 或 `/dev/sda`）、内存和网卡信息，并给出推荐 Profile：

```bash
just probe root@<IP>
# 非 22 端口：
just probe root@<IP> 2222
```

### 2. 本地预构建验证（不触碰目标主机）

```bash
# 从 1Password 读取公钥预构建
just build aliyun-ecs --hostname my-ecs --op-key "SSH Mac Key"

# 或直接传公钥字符串
just build generic-vps --hostname my-vps --disk /dev/sda --swap 2G --ssh-key "ssh-ed25519 AAAA..."
```

### 3. 正式改造为 NixOS 25.11

```bash
# 阿里云 ECS（自动启用国内中科大镜像，保留 Workbench 免密登录）
just bootstrap aliyun-ecs root@<IP> \
  --hostname my-ecs \
  --disk /dev/vda \
  --swap 2G \
  --op-key "SSH Mac Key"

# 海外 KVM VPS（BIOS / UEFI 双兼容，自定义盘符、端口与 Swap）
just bootstrap generic-vps root@<IP> \
  --hostname my-vps \
  --disk /dev/sda \
  --swap 2G \
  --port 22 \
  --ssh-key "ssh-ed25519 AAAA..."
```

> 若目标机无 `just`，可直接运行 `./scripts/bootstrap.sh <profile> <root@IP> [参数...]`，查看全部参数可运行 `./scripts/bootstrap.sh --help`。

### 4. 重装完成与后续交接

重装自动重启后，脚本会校验 SSH 登录，并输出：
- 新主机的 `hostname`、NixOS 版本、内存 / Swap 与磁盘分区状态；
- `/etc/ssh/ssh_host_ed25519_key.pub`（可直接登记到你的 `agenix` 规则中，随后由主 `nix-config` 仓库通过 `nixos-rebuild switch` 接管日常配置）。

## 阿里云 Workbench 保留说明

`aliyun-ecs` Profile 内置 [modules/aliyun-workbench.nix](modules/aliyun-workbench.nix)，自动处理 NixOS 与阿里云云助手的 3 处兼容性差异：

1. 打包官方静态链接 Go 二进制 `aliyun-service` 与 `ecs_config_instance_connect`；
2. 将 `ecs_config_instance_connect` 部署到 root-owned `0755` 目录 `/run/ecs-instance-connect/` 并写入 `sshd` 的 `AuthorizedKeysCommand`（避免 OpenSSH 拒绝 group-writable 的 `/nix/store` 路径）；
3. 通过 `systemd.tmpfiles` 提供 `/bin/bash`，并包装 `acs-plugin-manager`，使 Workbench 登录前下发的 `config_ecs_instance_connect --install` 检查直接成功返回，而不去改写 NixOS 只读的 `/etc/ssh/sshd_config`。

## 目录结构

```text
nixos-bootstrap/
├── flake.nix                   # Flake 入口与 3 套通用 Profile
├── Justfile                    # fmt / check / probe / build / bootstrap
├── target-default/default.nix  # 占位参数（默认空公钥以防误刷锁死）
├── profiles/
│   ├── common.nix              # 通用最小 NixOS 底座
│   ├── aliyun-ecs.nix          # 阿里云 ECS 适配
│   └── generic-vps.nix         # 海外通用 VPS 适配
├── modules/
│   ├── aliyun-workbench.nix    # 阿里云云助手 + Workbench 免密支持
│   ├── disko-uefi.nix          # 参数化 UEFI 单盘分区模板
│   └── disko-hybrid.nix        # 参数化 BIOS+UEFI 混合单盘分区模板
└── scripts/
    ├── probe.sh                # 远程主机只读探测脚本
    └── bootstrap.sh            # Docker 预构建 + kexec/disko/nixos-install 一键引导脚本
```

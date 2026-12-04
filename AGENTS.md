# AGENTS.md

通用远程裸机 / 云 VPS 引导工具仓库（所有 AI 代理共享的唯一真源；`CLAUDE.md` 直接导入本文件）。本仓库**只负责**将非 NixOS 主机改造成干净的最小 NixOS 25.11 底座，改造完成后交由主 `nix-config` 仓库接管日常配置。

## 验证与常用命令（仓库根目录执行）

```bash
just fmt                           # 使用 alejandra 格式化所有 Nix 文件
just check                         # 求值校验全部 3 套 Profile（macOS 无需 Linux builder）
just probe root@<IP>               # 只读探测目标机硬件、BIOS/UEFI、盘符与网络
just build <profile> [参数...]     # 仅在本地 Docker 预构建闭包，不触碰目标主机
```

- **高破坏性操作严禁未经用户明确确认直接执行**：`just bootstrap ...` / `./scripts/bootstrap.sh`（不带 `--build-only` 时会**格式化目标机整块系统盘**）。
- 执行正式重装前的标准流程：**1) `just probe` 探测确认盘符与引导方式 → 2) `just build` 预构建通过 → 3) 提醒用户打云盘快照并获明确确认 → 4) 执行 `just bootstrap` → 5) 验收 SSH、Swap/分区、主机 Ed25519 公钥（阿里云主机额外验收 `workbench exec`）**。

## 硬红线与约束（Guardrails）

1. **公开仓库零私有信息**：具体主机名（真实生产名）、公网/私网 IP、云实例 ID、SSH 公钥/私钥、用户名、邮箱或公司信息**绝不能**写入本仓库任何文件（含文档、注释、提交信息）。所有目标参数必须在运行时通过 `--override-input target` 注入。
2. **绝不锁定目标主机**：`target-default/default.nix` 故意保持 `sshAuthorizedKeys = []`，使 NixOS 内置断言在未注入公钥时强制报错，防止误刷无钥匙系统。
3. **绝不把个人私钥挂载进 Docker**：`scripts/bootstrap.sh` 必须仅使用临时生成的一次性 `deploy_key` 与目标机通信，并在退出时自动销毁。
4. **保持底座极简**：本仓库不引入桌面工具、Home Manager 或业务服务；业务配置属于主 `nix-config` 仓库。

## 踩坑点（Gotchas）

- **新文件必须 `git add`**：未跟踪的新文件对 Nix Flake 不可见。
- **macOS 临时目录与 Docker VM 挂载**：不要使用 `$TMPDIR`（`/var/folders/...`）：一方面 `/var` 是 `/private/var` 软链会被 Nix `path:` 拒绝，另一方面 OrbStack / Colima / Docker Desktop 默认不共享 `/var/folders` 给 Linux VM。脚本统一把临时目录放在 `$REPO_ROOT/.cache/`（已加入 `.gitignore`），`Justfile` 的 `check` 使用 `os.path.realpath`。
- **Kiri Docker 层数限制**：`nixos/nix:latest` 含 70+ overlayfs 层会在 Kiri 上触发 `rootfs` 挂载失败，因此 `scripts/bootstrap.sh` 使用单层 `debian:bookworm-slim` 初始化并缓存为 `nixos-amd64-builder:cached`。
- **`Justfile` 带空格参数传递**：必须保留 `set positional-arguments` 与 `set shell := ["bash", "-euo", "pipefail", "-c"]`，否则 `--op-key "SSH Mac Key"` 或 `--ssh-key "ssh-ed25519 ..."` 会被拆词。
- **国内主机 kexec 镜像加速**：`nixos-images` kexec 默认 `/etc/nix/nix.conf` 仅含海外 `cache.nixos.org`，在国内云主机易遇 HTTP/2 断流。`aliyun-ecs` 默认开启 `--china-mirror`，在 kexec 后自动切中科大镜像并写入 `http2 = false`、`http-connections = 8`，且在镜像回退失败时自动改为从本地 Docker 缓存直推。
- **阿里云 Workbench 免密三要素**（见 `modules/aliyun-workbench.nix`）：
  1. `ecs_config_instance_connect` 不能直接以 `/nix/store/...` 路径配置给 `sshd` 的 `AuthorizedKeysCommand`（OpenSSH 拒绝 group-writable 的 `/nix/store`），须在 `sshd.preStart` 拷贝至 root-owned `0755` 的 `/run/ecs-instance-connect/`；
  2. 阿里云下发脚本硬编码 `#!/bin/bash`，须通过 `systemd.tmpfiles.rules` 创建 `/bin/bash` 软链；
  3. 须包装 `acs-plugin-manager`，使 `config_ecs_instance_connect --install` 直接返回 0，避免其尝试修改只读的 `/etc/ssh/sshd_config`。

## 修改路由（改什么去哪里）

| 修改目标 | 位置 | 说明 |
| :--- | :--- | :--- |
| 新增 / 调整通用 Profile 入口 | `flake.nix`、`Justfile` | 同步更新 `just check` 的 Profile 列表 |
| 所有主机共享的基础 NixOS 配置 | `profiles/common.nix` | 保持极简（SSH / networkd / Flakes / zram / 基础排障工具） |
| 阿里云 ECS 专属适配 | `profiles/aliyun-ecs.nix`、`modules/aliyun-workbench.nix` | UEFI removable GRUB、USTC 缓存、云助手与 Workbench |
| 海外通用 VPS 适配 | `profiles/generic-vps.nix` | BIOS+UEFI 混合引导、BBR、官方缓存 |
| 磁盘分区模板 | `modules/disko-uefi.nix`、`modules/disko-hybrid.nix` | 参数化读取 `targetConfig.disk` / `targetConfig.swapSize` |
| 探测与远程引导流程 | `scripts/probe.sh`、`scripts/bootstrap.sh` | 修改后务必实测 `just build` 验证 |

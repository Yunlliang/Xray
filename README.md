# 介绍

最好用的 Xray 一键安装脚本 & 管理脚本

# 安全加固版安装与使用

### 1. 推荐安装方式（源码 + 本地模式 `-l`）

> 请在 **root** 用户下执行（支持 Ubuntu / Debian / CentOS / Alpine，仅 64 位系统）：

```bash
git clone https://github.com/Yunlliang/Xray.git
cd Xray
bash install.sh -l
```

说明：使用 `-l` 参数会直接从当前克隆仓库的 `src/` 目录安装安全加固版脚本，而不是从上游 `233boy/xray` 下载 `code.zip`。安装完成后默认自动生成一个 `hy2`（Hysteria2）配置并执行安装后安全自检。

### 2. 常用安装参数

```bash
bash install.sh -l -v v1.8.24                # 指定安装的 Xray 核心版本
bash install.sh -l -f /root/Xray-linux-64.zip # 使用本地离线 Xray 核心包
bash install.sh -l -p http://127.0.0.1:2333   # 通过代理下载核心与依赖
bash install.sh -h                            # 查看安装脚本帮助
```

### 3. 安全加固内容速览

- **开启 HTTPS 证书校验**：移除 `_wget` 中的 `--no-check-certificate`，并在依赖中自动确保安装 `ca-certificates`。
- **下载文件 SHA256 强制校验（Fail-Closed）**：Xray 核心（`.dgst`）、`jq`（`sha256sum.txt`）、`geoip.dat` / `geosite.dat`（`.sha256sum`）以及 Caddy（`checksums.txt`）均在下载后校验 SHA256 摘要及压缩包完整性，校验失败立即中止并清理。
- **安全临时目录**：使用 `mktemp -d`（权限 `0700`）创建专属临时目录，并通过 `trap` 在退出或异常中断时自动清理。
- **最小权限与 systemd 沙箱**：自动创建无登录系统用户 `xray` / `caddy` 运行服务；启用 `NoNewPrivileges=true`、`ProtectSystem=strict`、`ProtectHome=true`、`PrivateTmp=true`、`LockPersonality=true` 并仅保留 `CAP_NET_BIND_SERVICE` / `CAP_NET_ADMIN` 能力；收紧 `/etc/xray` 与 `/etc/xray/conf`（`0750`）、配置文件（`0640`）和 `/var/log/xray`（`0750`）权限。
- **安装后自动安全检查**：安装结束自动输出 systemd 服务状态、运行用户、沙箱配置、目录权限、`ss`/`netstat` 监听端口以及 `ufw` / `firewalld` / `nftables` / `iptables` 防火墙状态。

### 4. 日常管理常用命令

```bash
xray                    # 打开交互式管理菜单
xray add                # 添加配置（支持 reality / hy2 / xhttp / vws / tws / ss 等）
xray info [name]        # 查看配置详情
xray url [name]         # 查看分享链接
xray qr [name]          # 生成配置二维码
xray change [name] ...  # 修改配置（端口 / UUID / 域名 / 协议等）
xray del [name]         # 删除配置（直接删除，谨慎使用）

xray status             # 查看服务运行状态
xray start | stop | restart   # 启动 / 停止 / 重启 Xray 服务
xray log | logerr       # 查看访问日志 / 错误日志

xray update core        # 更新 Xray 核心（带 SHA256 校验）
xray update dat         # 更新 geoip.dat / geosite.dat（带 SHA256 校验）
xray update caddy       # 更新 Caddy（带 SHA256 校验）
```

> **注意**：请勿执行 `xray update sh` 或 `xray U`。当前脚本内 `is_sh_repo` 仍指向原上游仓库（`233boy/xray`），执行脚本自更新会覆盖本地安全加固版的 `src/` 文件。如需更新脚本，请从本仓库 `git pull` 拉取最新源码后重新覆盖或本地安装。

### 5. 安装后手动巡检命令

```bash
# 1) 检查服务运行状态、用户与 systemd 沙箱权限
systemctl status xray
systemctl show -p User,NoNewPrivileges,ProtectSystem,CapabilityBoundingSet xray

# 2) 检查实际监听端口
ss -tulnp | grep -E 'xray|caddy'

# 3) 检查本机防火墙放行情况（若使用云服务器，也需在安全组放行对应 TCP/UDP 端口；hy2 使用 UDP 端口）
ufw status
# 或 firewalld:
firewall-cmd --list-ports
```

# 特点

- 快速安装
- 无敌好用
- 零学习成本
- 自动化 TLS
- 简化所有流程
- 屏蔽 BT
- 屏蔽中国 IP
- 使用 API 操作
- 兼容 Xray 命令
- 强大的快捷参数
- 支持所有常用协议
- 一键添加 VLESS-REALITY (默认)
- 一键添加 Shadowsocks 2022
- 一键添加 VMess-(TCP/mKCP)
- 一键添加 VMess-(WS/gRPC)-TLS
- 一键添加 VLESS-(WS/gRPC/XHTTP)-TLS
- 一键添加 Trojan-(WS/gRPC)-TLS
- 一键添加 VMess-(TCP/mKCP) 动态端口
- 一键启用 BBR
- 一键更改伪装网站
- 一键更改 (端口/UUID/密码/域名/路径/加密方式/SNI/动态端口/等...)
- 还有更多...

# 设计理念

设计理念为：**高效率，超快速，极易用**

脚本基于作者的自身使用需求，以 **多配置同时运行** 为核心设计

并且专门优化了，添加、更改、查看、删除、这四项常用功能

你只需要一条命令即可完成 添加、更改、查看、删除、等操作

例如，添加一个配置仅需不到 1 秒！瞬间完成添加！其他操作亦是如此！

脚本的参数非常高效率并且超级易用，请掌握参数的使用

# 文档

安装及使用：https://233boy.com/xray/xray-script/

# 帮助

使用：`xray help`

```
Xray script v1.21 by 233boy
Usage: xray [options]... [args]...

基本:
   v, version                                      显示当前版本
   ip                                              返回当前主机的 IP
   pbk                                             同等于 xray x25519
   get-port                                        返回一个可用的端口
   ss2022                                          返回一个可用于 Shadowsocks 2022 的密码

一般:
   a, add [protocol] [args... | auto]              添加配置
   c, change [name] [option] [args... | auto]      更改配置
   d, del [name]                                   删除配置**
   i, info [name]                                  查看配置
   qr [name]                                       二维码信息
   url [name]                                      URL 信息
   log                                             查看日志
   logerr                                          查看错误日志

更改:
   dp, dynamicport [name] [start | auto] [end]     更改动态端口
   full [name] [...]                               更改多个参数
   id [name] [uuid | auto]                         更改 UUID
   host [name] [domain]                            更改域名
   port [name] [port | auto]                       更改端口
   path [name] [path | auto]                       更改路径
   passwd [name] [password | auto]                 更改密码
   key [name] [Private key | atuo] [Public key]    更改密钥
   type [name] [type | auto]                       更改伪装类型
   method [name] [method | auto]                   更改加密方式
   sni [name] [ ip | domain]                       更改 serverName
   seed [name] [seed | auto]                       更改 mKCP seed
   new [name] [...]                                更改协议
   web [name] [domain]                             更改伪装网站

进阶:
   dns [...]                                       设置 DNS
   dd, ddel [name...]                              删除多个配置**
   fix [name]                                      修复一个配置
   fix-all                                         修复全部配置
   fix-caddyfile                                   修复 Caddyfile
   fix-config.json                                 修复 config.json

管理:
   un, uninstall                                   卸载
   u, update [core | sh | dat | caddy] [ver]       更新
   U, update.sh                                    更新脚本
   s, status                                       运行状态
   start, stop, restart [caddy]                    启动, 停止, 重启
   t, test                                         测试运行
   reinstall                                       重装脚本

测试:
   client [name]                                   显示用于客户端 JSON, 仅供参考
   debug [name]                                    显示一些 debug 信息, 仅供参考
   gen [...]                                       同等于 add, 但只显示 JSON 内容, 不创建文件, 测试使用
   genc [name]                                     显示用于客户端部分 JSON, 仅供参考
   no-auto-tls [...]                               同等于 add, 但禁止自动配置 TLS, 可用于 *TLS 相关协议
   xapi [...]                                      同等于 xray api, 但 API 后端使用当前运行的 Xray 服务

其他:
   bbr                                             启用 BBR, 如果支持
   bin [...]                                       运行 Xray 命令, 例如: xray bin help
   api, x25519, tls, run, uuid  [...]              兼容 Xray 命令
   h, help                                         显示此帮助界面

谨慎使用 del, ddel, 此选项会直接删除配置; 无需确认
反馈问题) https://github.com/233boy/xray/issues
文档(doc) https://233boy.com/xray/xray-script/
```
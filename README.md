# frps

基于 [fatedier/frp](https://github.com/fatedier/frp) 的 frps 服务端一键安装与管理工具,支持 Linux 服务器(systemd / OpenRC,含 Alpine)和 Docker 两种部署方式.

当前 frp 版本:**v0.72.1**

## 特性

- **一键安装**:自动识别 CPU 架构(x86_64 / arm64 / armv7 / armv6 / riscv64 / loong64),下载后校验 sha256,写入 systemd 服务并设置开机自启
- **管理菜单**:安装后在 SSH 中直接输入 `frps` 即可打开菜单,安装、卸载、升级、状态、配置、启停、日志一站式管理
- **安全默认**:安装时自动生成随机 token 和面板密码(无默认弱口令),管理面板默认可外网访问(随机强密码),强制客户端 TLS 连接,限制客户端可占用的端口范围
- **国内可用**:下载源自动回退(官方 → 国内镜像),国内服务器连不上 GitHub 也能装
- **升级可回滚**:升级前自动备份旧二进制和配置,新版启动失败自动回滚

## 快速安装

需要 root(或 sudo);支持 systemd 与 OpenRC(Alpine 自动补装 bash/curl).

```shell
wget https://raw.githubusercontent.com/alay2022/frps/master/frps_linux_install.sh && chmod +x frps_linux_install.sh && sudo ./frps_linux_install.sh
```

国内机器连不上 GitHub 时,脚本本身走镜像下载(脚本内部下载 frp 时会自动切换镜像源):

```shell
wget https://gh-proxy.com/https://raw.githubusercontent.com/alay2022/frps/master/frps_linux_install.sh && chmod +x frps_linux_install.sh && sudo ./frps_linux_install.sh
```

也可以指定单个下载镜像:

```shell
sudo FRP_MIRROR="https://gh-proxy.com/" ./frps_linux_install.sh
```

安装结束会打印随机生成的 `auth.token` 和面板密码,**请妥善保存**:frpc 端需填写相同的 token,面板密码用于登录管理面板.

指定 frp 版本安装:

```shell
sudo ./frps_linux_install.sh 0.72.1
```

## 管理菜单

安装后在 SSH 中直接输入 `frps` 打开管理菜单,菜单顶部显示版本、运行状态和开机自启状态:

```
================ frps 管理菜单 ================
 版本: v0.72.1   状态: 运行中   开机自启: 已开启
===============================================
  1) 安装 frps        7) 启动
  2) 卸载 frps        8) 停止
  3) 升级 frps        9) 重启
  4) 状态查询        10) 查看日志
  5) 查看配置        11) 开机自启 开/关
  6) 修改配置         0) 退出
===============================================
```

也可以使用子命令:

| 命令 | 说明 |
| --- | --- |
| `frps install [版本]` | 安装(默认开机自启,自动生成随机 token/密码) |
| `frps uninstall [-y]` | 卸载(`-y` 跳过确认) |
| `frps update [版本]` | 升级(不填版本则查最新版,失败自动回滚) |
| `frps status` | 状态查询(版本/运行状态/开机自启/监听端口) |
| `frps start` / `stop` / `restart` | 启动 / 停止 / 重启 |
| `frps enable` / `disable` | 设置 / 取消开机自启 |
| `frps config` | 查看配置 |
| `frps edit` | 修改配置(自动备份、校验,提示重启生效) |
| `frps log [-f]` | 查看日志(`-f` 实时跟踪) |
| `frps version` | 查看版本 |

## 配置说明

配置文件位于 `/usr/local/frp/frps.toml`,推荐用 `frps edit` 修改(改完自动校验).默认配置要点:

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `bindPort` | `5010` | frpc 连接端口(TCP) |
| `quicBindPort` | `5010` | QUIC 连接端口(UDP) |
| `vhostHTTPPort` / `vhostHTTPSPort` | `80` / `443` | HTTP/HTTPS 虚拟主机端口,本机已有 nginx 占用时请改 |
| `auth.token` | 随机生成 | frpc 端需填写相同 token |
| `webServer.addr` / `port` | `0.0.0.0` / `5011` | 管理面板,默认可外网访问;只需本机访问改 `127.0.0.1` |
| `webServer.user` / `password` | `admin` / 随机生成 | 面板登录账号密码 |
| `transport.tls.force` | `true` | 强制客户端 TLS 连接(frpc 0.50+ 默认开启,旧版 frpc 需升级) |
| `allowPorts` | `1024-65535` | 限制客户端可占用的远程端口范围 |
| `maxPortsPerClient` | `8` | 单个客户端最多占用的端口数 |
| `log.to` | `console` | 日志输出到控制台,`frps log` 查看(systemd 走 journalctl,Alpine 走 /var/log/frps.log) |

管理面板默认外网可访问,靠随机生成的强密码保护;建议在防火墙限制来源 IP,不需要外网访问时把 `webServer.addr` 改为 `127.0.0.1`.

## 防火墙

请在防火墙/云服务器安全组放行以下端口(按默认配置,改了配置请同步调整):

- `5010/tcp`:frpc 连接端口
- `5010/udp`:QUIC 连接端口
- `80/tcp`、`443/tcp`:HTTP/HTTPS vhost 端口
- `5011/tcp`:管理面板端口(不需要外网访问面板可不放行)

## 升级与卸载

升级到最新版(自动备份,失败回滚):

```shell
frps update
```

卸载(会删除配置文件,执行时需确认):

```shell
frps uninstall
```

也可以用卸载脚本:

```shell
wget https://raw.githubusercontent.com/alay2022/frps/master/frps_linux_uninstall.sh && chmod +x frps_linux_uninstall.sh && sudo ./frps_linux_uninstall.sh
```

## Docker 部署

先准备好配置文件.克隆本仓库并修改 `frps.toml`,**把 `CHANGE_ME_TOKEN` 和 `CHANGE_ME_PASSWORD` 改成自己的随机字符串,否则容器会拒绝启动**:

```shell
git clone https://github.com/alay2022/frps
vi frps/frps.toml
```

启动容器(镜像支持 amd64 / arm64 / armv7):

```shell
docker run -d --name=frps --restart=always \
    --network host \
    -v $(pwd)/frps/frps.toml:/frp/frps.toml \
    alay2022/frps
```

镜像标签可用 `alay2022/frps:0.72.1` 锁定版本.`-v` 挂载路径也可以换成任意位置的 frps.toml.

修改配置后重启容器生效,日志用 `docker logs` 查看:

```shell
docker restart frps
docker logs -f frps
```

## 常见问题

**frpc 连不上?**
检查 frpc 的 `serverPort` 是否为 `5010`、`auth.token` 是否与服务端一致、防火墙是否放行 `5010/tcp`(QUIC 方式还需 `5010/udp`),以及 frpc 版本是否在 0.50 以上(服务端强制 TLS).

**面板打不开?**
先在服务器本机用 `curl http://127.0.0.1:5011` 验证面板是否正常;本机通、外网不通,多为防火墙/安全组或端口映射没放行 `5011/tcp`.

**80/443 端口冲突?**
本机已有 nginx 等服务占用时,修改 `vhostHTTPPort`/`vhostHTTPSPort` 为其他端口,或不用 HTTP vhost 时直接删除这两行.

**国内下载失败?**
脚本会自动切换镜像源;仍失败可手动指定:`sudo FRP_MIRROR="https://gh-proxy.com/" ./frps_linux_install.sh`.

## 更新日志

- **2026-12-16** 升级 frp 到 v0.72.1;新增 `frps` 管理菜单命令(安装/卸载/升级/状态/配置/启停/日志/开机自启);安装自动生成随机 token 和面板密码,管理面板默认只监听本机;下载增加 sha256 校验与镜像自动回退;Docker 镜像升级 Alpine、校验下载文件、占位符配置拒绝启动
- **2024-02-25** 支持 toml 配置文件

## 链接

- frp 原项目:[fatedier/frp](https://github.com/fatedier/frp)
- frp 官方文档:[gofrp.org](https://gofrp.org/zh-cn/)

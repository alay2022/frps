# frps
## 项目简介
基于 [fatedier/frp](https://github.com/fatedier/frp) 原版 frp 内网穿透服务端 frps 的一键安装卸载脚本和 docker 镜像.支持 Linux 服务器和 docker 等多种环境安装部署.

当前 frp 版本:**v0.72.1**(安装脚本可用环境变量 `FRP_VERSION` 指定其他版本)

## 更新
- **2026-12-16** 升级 frp 到 v0.72.1;安装时自动生成随机 token 和面板密码(不再有默认弱口令),管理面板默认只监听本机;下载增加 sha256 校验,官方源失败自动切换国内镜像;脚本增加 root/架构/错误检查,下载失败不再误报成功;Docker 镜像升级 Alpine、校验下载文件、占位符配置拒绝启动;GitHub Actions 升级,未配置 Harbor 时自动跳过.
- **2024-02-25** 更新到新版本,支持 toml 配置文件.
- **2021-05-31** 更新国内镜像方便使用
- **2021-05-31** 更新 Linux 一键安装脚本同时支持 X86 和 ARM
- **2021-05-29** 更新从`0.36.2`版本起 docker 镜像同时支持 X86 和 ARM

## 使用

### 一键脚本
安装(需 root 或 sudo;支持 x86_64 / arm64 / armv7 / armv6 / riscv64 / loong64,需 systemd)
```shell
wget https://raw.githubusercontent.com/alay2022/frps/master/frps_linux_install.sh && chmod +x frps_linux_install.sh && sudo ./frps_linux_install.sh
```
国内机器连不上 GitHub 时,脚本本身也可以走镜像下载(脚本内部下载 frp 时会自动切换镜像源):
```shell
wget https://gh-proxy.com/https://raw.githubusercontent.com/alay2022/frps/master/frps_linux_install.sh && chmod +x frps_linux_install.sh && sudo ./frps_linux_install.sh
```
也可以指定单个镜像:
```shell
sudo FRP_MIRROR="https://gh-proxy.com/" ./frps_linux_install.sh
```
安装结束会打印随机生成的 `auth.token` 和面板密码,**请妥善保存**:frpc 端需填写相同的 token,面板密码用于登录管理面板.
安装时默认写入 systemd 系统配置并设置**开机自启**.

### 管理菜单
安装后在 SSH 中直接输入 `frps` 即可打开管理菜单(安装/卸载/升级/状态/查看与修改配置/启停/日志/开机自启):
```shell
frps
```
也可以用子命令:
```shell
frps status     # 状态查询(版本/运行状态/开机自启/监听端口)
frps config     # 查看配置
frps edit       # 修改配置(自动校验,提示重启生效)
frps restart    # 重启(stop/start 同理)
frps update     # 升级到最新版(也可 frps update 0.72.1 指定版本)
frps log        # 查看日志(frps log -f 实时跟踪)
frps enable     # 设置开机自启(frps disable 取消)
frps uninstall  # 卸载
```

卸载(会删除配置文件,执行时需确认;加 `-y` 跳过确认)
```shell
wget https://raw.githubusercontent.com/alay2022/frps/master/frps_linux_uninstall.sh && chmod +x frps_linux_uninstall.sh && sudo ./frps_linux_uninstall.sh
```

### 防火墙
请在防火墙/云服务器安全组放行以下端口(按默认配置,改了配置请同步调整):
- `5010/tcp`:frpc 连接端口
- `5010/udp`:QUIC 连接端口
- `80/tcp`、`443/tcp`:HTTP/HTTPS vhost 端口(如本机已有 nginx 占用,请改 `vhostHTTPPort`/`vhostHTTPSPort`)

管理面板 `5011` 默认只监听 `127.0.0.1`,不对外开放.如需远程访问,把 `webServer.addr` 改为 `0.0.0.0`,并在防火墙限制来源 IP.

### frps相关命令
```shell
sudo systemctl start frps
# 启动服务
sudo systemctl enable frps
# 开机自启
sudo systemctl status frps
# 状态查询
sudo systemctl restart frps
# 重启服务
sudo systemctl stop frps
# 停止服务
sudo journalctl -u frps -f
# 查看日志
```

### docker 部署
为避免因 **frps.toml** 文件的挂载,格式或者配置的错误导致容器无法正常运行并循环重启.请确保先配置好 **frps.toml** 后再执行启动.
**注意:配置中的 `CHANGE_ME_TOKEN` 和 `CHANGE_ME_PASSWORD` 必须改成自己的随机字符串,否则容器会拒绝启动.**

先 **git clone** 本仓库,并正确配置 **frps.toml** 文件.
```shell
git clone https://github.com/alay2022/frps
# git clone 本仓库
vi frps/frps.toml
# 配置 frps.toml 文件(改掉 CHANGE_ME_TOKEN 和 CHANGE_ME_PASSWORD)
```
启动容器
```shell
docker run -d --name=frps --restart=always \
    --network host \
    -v $(pwd)/frps/frps.toml:/frp/frps.toml \
    alay2022/frps
```
> 以上命令 -v 挂载的路径是以 git clone 本仓库为例,也可以在任意位置手动创建 frps.toml 文件,并修改命令中的挂载路径.镜像标签可用 `alay2022/frps:0.72.1` 锁定版本.

服务运行中修改 **frps.toml** 配置后需重启 **frps** 服务.
```shell
vi frps/frps.toml
# 修改 frps.toml 配置
docker restart frps
# 重启 frps 容器即可生效
docker logs -f frps
# 查看日志
```

## 链接

- 原版frp项目 [fatedier/frp](https://github.com/fatedier/frp)

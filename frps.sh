#!/usr/bin/env bash
# frps 管理脚本:SSH 中直接运行 frps 打开菜单,或使用子命令:
#   frps install [版本]   安装(默认开机自启)
#   frps uninstall [-y]   卸载
#   frps update [版本]    升级(不填版本则查最新版)
#   frps status           状态查询
#   frps start|stop|restart|enable|disable
#   frps config           查看配置
#   frps edit             修改配置(改完自动校验并提示重启)
#   frps log [-f]         查看日志
#   frps version          查看版本
set -uo pipefail
PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin:~/bin:$PATH
export PATH

# ---------- 变量 ----------
DEFAULT_VERSION="0.72.1"
REPO="alay2022/frps"
FRP_PATH="${FRP_INSTALL_DIR:-/usr/local/frp}"
FRP_BIN="${FRP_PATH}/frps"
FRP_CONF="${FRP_PATH}/frps.toml"
# init 系统:systemd 或 openrc(Alpine),可用 FRP_INIT_SYSTEM 强制指定
init_system() {
    if [ -n "${FRP_INIT_SYSTEM:-}" ]; then echo "$FRP_INIT_SYSTEM"; return; fi
    if [ -d /run/systemd/system ]; then echo "systemd"; return; fi
    if command -v rc-service >/dev/null 2>&1; then echo "openrc"; return; fi
    if command -v systemctl >/dev/null 2>&1; then echo "systemd"; return; fi
    echo "unknown"
}
INIT_SYSTEM="$(init_system)"
if [ "$INIT_SYSTEM" = "openrc" ]; then
    SERVICE_PATH="${FRP_SERVICE_PATH:-/etc/init.d/frps}"
    LOG_FILE="${FRP_LOG_FILE:-/var/log/frps.log}"
else
    SERVICE_PATH="${FRP_SERVICE_PATH:-/etc/systemd/system/frps.service}"
    LOG_FILE=""
fi
MENU_BIN="${FRP_MENU_BIN:-/usr/local/bin/frps}"
SELF_PATH="$(readlink -f "$0")"
SYSTEMCTL="${FRP_SYSTEMCTL:-systemctl}"
JOURNALCTL="${FRP_JOURNALCTL:-journalctl}"
# 下载源:官方优先,失败自动切换国内镜像.可用环境变量 FRP_MIRROR 指定单个镜像前缀
MIRRORS=("" "https://gh-proxy.com/" "https://fastgit.cc/" "https://ghproxy.imciel.com/" "https://tvv.tw/")
if [ -n "${FRP_MIRROR:-}" ]; then
    MIRRORS=("$FRP_MIRROR")
fi

if [ -t 1 ]; then
    Green="\033[32m"; Red="\033[31m"; Yellow="\033[33m"; Font="\033[0m"
else
    Green=""; Red=""; Yellow=""; Font=""
fi

info() { echo -e "${Green}$*${Font}"; }
warn() { echo -e "${Yellow}$*${Font}"; }
err()  { echo -e "${Red}错误: $*${Font}" >&2; }

need_root() {
    if [ "$(id -u)" -ne 0 ]; then
        err "请使用 root 运行,或加 sudo 执行."
        return 1
    fi
}

is_installed() { [ -x "$FRP_BIN" ] && [ -f "$FRP_CONF" ]; }

cur_version() {
    if [ -x "$FRP_BIN" ]; then
        "$FRP_BIN" --version 2>/dev/null || echo "未知"
    else
        echo "未安装"
    fi
}

svc_active() {
    if [ "$INIT_SYSTEM" = "openrc" ]; then
        rc-service frps status >/dev/null 2>&1
    else
        "$SYSTEMCTL" is-active --quiet frps 2>/dev/null
    fi
}
svc_enabled() {
    if [ "$INIT_SYSTEM" = "openrc" ]; then
        rc-update show default 2>/dev/null | grep -qE '^\s*frps\s'
    else
        "$SYSTEMCTL" is-enabled --quiet frps 2>/dev/null
    fi
}
svc_reload() { [ "$INIT_SYSTEM" = "systemd" ] && "$SYSTEMCTL" daemon-reload || true; }
svc_enable_now() {
    if [ "$INIT_SYSTEM" = "openrc" ]; then
        rc-update add frps default >/dev/null 2>&1 || true
        rc-service frps restart
    else
        "$SYSTEMCTL" enable --now frps
    fi
}

pause() {
    if [ -t 0 ]; then
        printf "按回车返回菜单..."
        read -r _ || true
    fi
}

confirm() {
    # confirm "提示" ; 返回 0 表示确认
    local ans
    printf "%s [y/N] " "$1"
    read -r ans || return 1
    case "$ans" in
        y | Y | yes | YES) return 0 ;;
        *) return 1 ;;
    esac
}

# ---------- 下载 ----------
download() {
    # download <url> <输出文件>:依次尝试各下载源
    local url="$1" out="$2" mirror
    for mirror in "${MIRRORS[@]}"; do
        if command -v curl >/dev/null 2>&1; then
            curl -fsSL --connect-timeout 10 --retry 2 -o "$out" "${mirror}${url}" && return 0
        elif command -v wget >/dev/null 2>&1; then
            wget -q --timeout=15 --tries=2 -O "$out" "${mirror}${url}" && return 0
        else
            err "未找到 curl/wget."
            return 1
        fi
        warn "下载失败(${mirror:-官方源}),尝试下一个源..."
    done
    return 1
}

ensure_deps() {
    if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
        info "正在安装 curl..."
        if command -v apt-get >/dev/null 2>&1; then
            apt-get update && apt-get install -y curl
        elif command -v dnf >/dev/null 2>&1; then
            dnf install -y curl
        elif command -v yum >/dev/null 2>&1; then
            yum install -y curl
        elif command -v apk >/dev/null 2>&1; then
            apk add --no-cache curl
        else
            err "无法自动安装 curl,请先手动安装 curl 或 wget."
            return 1
        fi
    fi
    command -v tar >/dev/null 2>&1 || { err "未找到 tar,请先安装 tar."; return 1; }
}

detect_platform() {
    case "$(uname -m)" in
        x86_64)          echo "amd64" ;;
        aarch64 | arm64) echo "arm64" ;;
        armv7l | armv7)  echo "arm" ;;
        armv6l)          echo "arm_hf" ;;
        riscv64)         echo "riscv64" ;;
        loongarch64)     echo "loong64" ;;
        *) return 1 ;;
    esac
}

fetch_latest_version() {
    # 查询上游最新版本号(不带 v),失败返回空
    local mirror json ver
    for mirror in "${MIRRORS[@]}"; do
        if command -v curl >/dev/null 2>&1; then
            json="$(curl -fsSL --connect-timeout 10 --max-time 20 "${mirror}https://api.github.com/repos/fatedier/frp/releases/latest" 2>/dev/null)" || continue
        else
            json="$(wget -qO- --timeout=15 "${mirror}https://api.github.com/repos/fatedier/frp/releases/latest" 2>/dev/null)" || continue
        fi
        ver="$(printf '%s' "$json" | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"v\([^"]*\)".*/\1/p' | head -1)"
        if [ -n "$ver" ]; then
            echo "$ver"
            return 0
        fi
    done
    return 1
}

download_frp_binary() {
    # download_frp_binary <版本> <目标文件>:下载+sha256 校验+解压出 frps
    local version="$1" dest="$2" platform file tmp expected actual
    platform="$(detect_platform)" || { err "不支持的 CPU 架构: $(uname -m)"; return 1; }
    file="frp_${version}_linux_${platform}"
    # 临时目录放在安装目录下,避免 /tmp 是小容量 tmpfs/配额盘时解压失败
    mkdir -p "$FRP_PATH" 2>/dev/null || true
    tmp="$(mktemp -d "${FRP_PATH}/.tmp.XXXXXX" 2>/dev/null || mktemp -d)" || return 1

    info "正在下载 frp v${version} (${platform})..."
    if ! download "https://github.com/fatedier/frp/releases/download/v${version}/${file}.tar.gz" "${tmp}/${file}.tar.gz"; then
        err "frp 压缩包下载失败,请检查网络后重试."
        rm -rf "$tmp"; return 1
    fi
    if ! download "https://github.com/fatedier/frp/releases/download/v${version}/frp_sha256_checksums.txt" "${tmp}/sums.txt"; then
        err "校验文件下载失败,为安全起见已中止."
        rm -rf "$tmp"; return 1
    fi
    expected="$(awk -v f="${file}.tar.gz" '$2 == f {print $1}' "${tmp}/sums.txt")"
    if [ -z "$expected" ]; then
        err "校验文件中未找到 ${file}.tar.gz,已中止."
        rm -rf "$tmp"; return 1
    fi
    if command -v sha256sum >/dev/null 2>&1; then
        actual="$(sha256sum "${tmp}/${file}.tar.gz" | awk '{print $1}')"
    else
        actual="$(shasum -a 256 "${tmp}/${file}.tar.gz" | awk '{print $1}')"
    fi
    if [ "$actual" != "$expected" ]; then
        err "sha256 校验不通过,文件可能损坏或被篡改,已中止."
        rm -rf "$tmp"; return 1
    fi
    info "sha256 校验通过."
    # 只解压 frps 一个文件(不解压 frpc),并在解压前删掉压缩包,降低磁盘峰值占用
    if ! tar -xzf "${tmp}/${file}.tar.gz" -C "$tmp" "${file}/frps" 2>/dev/null; then
        rm -f "${tmp}/${file}.tar.gz" "${tmp}/sums.txt"
        err "解压失败,多为磁盘空间/配额不足.请运行 df -h 检查,并清理日志或旧文件后重试."
        rm -rf "$tmp"; return 1
    fi
    rm -f "${tmp}/${file}.tar.gz" "${tmp}/sums.txt"
    if [ ! -f "${tmp}/${file}/frps" ]; then
        err "压缩包中未找到 frps 二进制文件."
        rm -rf "$tmp"; return 1
    fi
    mkdir -p "$(dirname "$dest")"
    install -m 0755 "${tmp}/${file}/frps" "$dest" || { rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
}

rand_str() {
    head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-32
}

# ---------- 配置与服务 ----------
write_default_config() {
    # write_default_config <token> <面板密码>:与仓库 frps.toml 保持一致
    local token="$1" password="$2"
    # OpenRC 没有 journald 轮转:让 frp 自己写文件并按天清理,避免小硬盘被日志撑满
    # systemd 继续输出到控制台,由 journald 轮转
    local log_lines
    if [ "$INIT_SYSTEM" = "openrc" ]; then
        log_lines="log.to = \"${LOG_FILE}\"
log.level = \"info\"
log.maxDays = 3"
    else
        log_lines="log.to = \"console\"
log.level = \"info\""
    fi
    cat >"$FRP_CONF" <<EOF
bindAddr = "0.0.0.0"
bindPort = 5010
quicBindPort = 5010

vhostHTTPPort = 80
vhostHTTPSPort = 443

auth.method = "token"
auth.token = "${token}"

# 管理面板默认监听 0.0.0.0 可外网访问,如只需本机访问改为 "127.0.0.1"
webServer.addr = "0.0.0.0"
webServer.port = 5011
webServer.user = "admin"
webServer.password = "${password}"
webServer.pprofEnable = false

transport.maxPoolCount = 2000
transport.tcpMux = true
transport.tcpMuxKeepaliveInterval = 60
transport.tcpKeepalive = 7200
transport.tls.force = true

${log_lines}

maxPortsPerClient = 8
allowPorts = [{ start = 1024, end = 65535 }]
udpPacketSize = 1500
natholeAnalysisDataReserveHours = 168
EOF
    chmod 600 "$FRP_CONF"
}

write_service() {
    mkdir -p "$(dirname "$SERVICE_PATH")"
    if [ "$INIT_SYSTEM" = "openrc" ]; then
        cat >"$SERVICE_PATH" <<EOF
#!/sbin/openrc-run
name="frps"
description="Frp Server Service"
command="${FRP_BIN}"
command_args="-c ${FRP_CONF}"
command_background=true
pidfile="/run/\${RC_SVCNAME}.pid"
error_log="/var/log/frps-error.log"

depend() {
    need net
    after firewall
}
EOF
        chmod +x "$SERVICE_PATH"
        return 0
    fi
    # systemd:与仓库 frps.service 保持一致;默认开机自启在 install 时 enable
    cat >"$SERVICE_PATH" <<EOF
[Unit]
Description=Frp Server Service
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=${FRP_PATH}
ExecStart=${FRP_BIN} -c ${FRP_CONF}
Restart=on-failure
RestartSec=5s
LimitNOFILE=1048576
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=full

[Install]
WantedBy=multi-user.target
EOF
}

install_menu() {
    # 把管理脚本自身装到 /usr/local/bin/frps,SSH 中直接敲 frps 即可
    if [ "$SELF_PATH" != "$MENU_BIN" ]; then
        mkdir -p "$(dirname "$MENU_BIN")"
        install -m 0755 "$SELF_PATH" "$MENU_BIN"
    fi
}

# ---------- 安装 / 卸载 / 升级 ----------
do_install() {
    # do_install [版本] [keep|reset]:keep=重装保留配置,reset=重装重置配置
    local version="${1:-$DEFAULT_VERSION}" mode="${2:-}"
    need_root || return 1
    if [ "$INIT_SYSTEM" = "unknown" ]; then
        err "未检测到 systemd 或 OpenRC,无法注册系统服务."
        return 1
    fi

    if is_installed && [ -z "$mode" ]; then
        warn "检测到已安装 frps v$(cur_version)."
        if [ -t 0 ]; then
            echo "  1) 升级到 v${version}(保留配置)"
            echo "  2) 重装并保留现有配置"
            echo "  3) 重装并重置配置(生成新的随机 token/密码)"
            echo "  0) 取消"
            printf "请选择 [0-3]: "
            local choice; read -r choice || return 1
            case "$choice" in
                1) do_update "$version"; return $? ;;
                2) mode="keep" ;;
                3) mode="reset" ;;
                *) echo "已取消."; return 0 ;;
            esac
        else
            err "已安装.升级请用 frps update,重装请在菜单中操作."
            return 1
        fi
    fi

    ensure_deps || return 1
    mkdir -p "$FRP_PATH"

    local tmp_bin="${FRP_PATH}/.frps.new"
    download_frp_binary "$version" "$tmp_bin" || return 1

    local token="" password=""
    if [ "$mode" = "keep" ] && [ -f "$FRP_CONF" ]; then
        cp -a "$FRP_CONF" "${FRP_CONF}.bak-$(date +%Y%m%d%H%M%S)"
        info "已保留现有配置(备份为 ${FRP_CONF}.bak-*)."
    else
        token="$(rand_str)"; password="$(rand_str)"
        write_default_config "$token" "$password"
    fi

    mv -f "$tmp_bin" "$FRP_BIN"
    chmod 755 "$FRP_BIN"

    if ! "$FRP_BIN" verify -c "$FRP_CONF"; then
        err "frps.toml 配置校验失败,请检查 ${FRP_CONF}"
        return 1
    fi

    write_service
    install_menu
    svc_reload
    # 默认写入系统配置并开机自启,同时立即启动
    svc_enable_now

    if ! svc_active; then
        err "frps 启动失败,请运行 frps log 查看日志."
        return 1
    fi

    echo -e "${Green}====================================================================${Font}"
    info "frps v${version} 安装成功,已启动并设置开机自启."
    if [ -n "$token" ]; then
        info "请妥善保存随机生成的凭据,frpc 端需填写相同的 token:"
        echo -e "${Red}  auth.token      = ${token}${Font}"
        echo -e "${Red}  面板密码(admin) = ${password}${Font}"
    fi
    info "配置文件: ${FRP_CONF}"
    info "管理面板监听 0.0.0.0:5011,可外网访问,请在防火墙放行 5011/tcp 并妥善保管面板密码."
    info "请在防火墙/安全组放行: 5010/tcp、5010/udp(QUIC)、80/tcp、443/tcp."
    info "以后在 SSH 中直接输入 frps 即可打开管理菜单."
    echo -e "${Green}====================================================================${Font}"
}

do_uninstall() {
    need_root || return 1
    if [ "${1:-}" != "-y" ] && [ "${1:-}" != "--yes" ]; then
        confirm "将停止 frps 并删除 ${FRP_PATH}(含配置文件)、systemd 服务和管理命令,确认卸载?" || { echo "已取消."; return 0; }
    fi
    if [ "$INIT_SYSTEM" = "openrc" ]; then
        rc-service frps stop 2>/dev/null || true
        rc-update del frps default 2>/dev/null || true
    else
        "$SYSTEMCTL" stop frps 2>/dev/null || true
        "$SYSTEMCTL" disable frps 2>/dev/null || true
    fi
    rm -rf "$FRP_PATH"
    rm -f "$SERVICE_PATH" /lib/systemd/system/frps.service /etc/init.d/frps
    svc_reload
    [ "$INIT_SYSTEM" = "systemd" ] && "$SYSTEMCTL" reset-failed frps 2>/dev/null || true
    # 删除管理命令自身(若当前正是它)
    if [ "$SELF_PATH" = "$MENU_BIN" ]; then
        rm -f "$MENU_BIN"
    fi
    info "卸载成功,相关文件已清理完毕."
    # 从菜单卸载后直接退出,避免菜单继续操作已删除的服务
    [ "${IN_MENU:-0}" = "1" ] && exit 0
    return 0
}

do_update() {
    # do_update [版本]:不填则查询最新版
    local version="${1:-}"
    need_root || return 1
    is_installed || { err "尚未安装 frps,请先运行 frps install."; return 1; }
    ensure_deps || return 1

    if [ -z "$version" ]; then
        info "正在查询最新版本..."
        version="$(fetch_latest_version)" || version=""
        if [ -z "$version" ]; then
            warn "查询最新版失败,使用脚本内置版本 v${DEFAULT_VERSION}."
            version="$DEFAULT_VERSION"
        fi
    fi

    local current; current="$(cur_version)"
    if [ "$current" = "$version" ]; then
        info "当前已是 v${version},无需升级."
        return 0
    fi
    info "当前版本 v${current},将升级到 v${version}."

    local was_active=0
    svc_active && was_active=1

    # 先清掉历次升级留下的旧二进制备份(每个约 21MB),给小硬盘腾地方
    rm -f "${FRP_BIN}.bak-"*
    local tmp_bin="${FRP_PATH}/.frps.new"
    download_frp_binary "$version" "$tmp_bin" || return 1

    if ! "$tmp_bin" verify -c "$FRP_CONF"; then
        err "新版本校验现有配置失败,已取消升级(旧版本未动)."
        rm -f "$tmp_bin"
        return 1
    fi

    cp -a "$FRP_BIN" "${FRP_BIN}.bak-${current}"
    cp -a "$FRP_CONF" "${FRP_CONF}.bak-$(date +%Y%m%d%H%M%S)"
    mv -f "$tmp_bin" "$FRP_BIN"
    chmod 755 "$FRP_BIN"
    write_service
    install_menu
    svc_reload

    if [ "$was_active" = "1" ]; then
        svc_action restart >/dev/null
        if ! svc_active; then
            err "新版本启动失败,正在回滚到 v${current}..."
            cp -a "${FRP_BIN}.bak-${current}" "$FRP_BIN"
            svc_action restart >/dev/null
            svc_active && warn "已回滚并恢复运行." || err "回滚后仍无法启动,请运行 frps log 查看日志."
            return 1
        fi
    fi
    # 升级已成功,删掉旧二进制备份省空间;需要回退时 frps update <旧版本> 即可
    rm -f "${FRP_BIN}.bak-${current}"
    info "升级成功: v${current} -> v$(cur_version)."
}

# ---------- 状态与服务控制 ----------
do_status() {
    if ! is_installed; then
        warn "frps 尚未安装.运行 frps install 进行安装."
        return 0
    fi
    echo "版本:     v$(cur_version)"
    if svc_active; then echo -e "运行状态: ${Green}运行中${Font}"; else echo -e "运行状态: ${Red}已停止${Font}"; fi
    if svc_enabled; then echo -e "开机自启: ${Green}已开启${Font}"; else echo -e "开机自启: ${Yellow}已关闭${Font}"; fi
    echo "配置文件: ${FRP_CONF}"
    echo "监听端口:"
    if command -v ss >/dev/null 2>&1; then
        ss -tulnp 2>/dev/null | grep -E 'frps|State' || echo "  (未检测到 frps 监听)"
    elif command -v netstat >/dev/null 2>&1; then
        # Alpine busybox netstat:不用 -p(慢/不支持),按配置端口过滤
        local ports
        ports="$(grep -oE '(bindPort|quicBindPort|vhostHTTPPort|vhostHTTPSPort|webServer\.port)[[:space:]]*=[[:space:]]*[0-9]+' "$FRP_CONF" | grep -oE '[0-9]+$' | sort -u | paste -sd'|' -)"
        netstat -tuln 2>/dev/null | grep -E ":(${ports})[[:space:]]" || echo "  (未检测到 frps 监听)"
    else
        echo "  (无 ss/netstat,跳过;Alpine 可 apk add iproute2)"
    fi
    echo "----------------------------------------"
    if [ "$INIT_SYSTEM" = "openrc" ]; then
        rc-service frps status 2>/dev/null || true
    else
        "$SYSTEMCTL" status frps --no-pager -n 10 2>/dev/null || true
    fi
}

svc_action() {
    # svc_action start|stop|restart|enable|disable
    need_root || return 1
    is_installed || { err "尚未安装 frps."; return 1; }
    if [ "$INIT_SYSTEM" = "openrc" ]; then
        case "$1" in
            start)   rc-service frps start && info "frps 已启动." ;;
            stop)    rc-service frps stop && info "frps 已停止." ;;
            restart) rc-service frps restart && info "frps 已重启." ;;
            enable)  rc-update add frps default && info "已设置开机自启." ;;
            disable) rc-update del frps default && info "已取消开机自启." ;;
        esac
    else
        case "$1" in
            start)   "$SYSTEMCTL" start frps && info "frps 已启动." ;;
            stop)    "$SYSTEMCTL" stop frps && info "frps 已停止." ;;
            restart) "$SYSTEMCTL" restart frps && info "frps 已重启." ;;
            enable)  "$SYSTEMCTL" enable frps && info "已设置开机自启." ;;
            disable) "$SYSTEMCTL" disable frps && info "已取消开机自启." ;;
        esac
    fi
}

do_log() {
    if [ "$INIT_SYSTEM" = "openrc" ]; then
        [ -f "$LOG_FILE" ] || { warn "日志文件不存在: ${LOG_FILE}"; return 0; }
        if [ "${1:-}" = "-f" ]; then
            tail -f "$LOG_FILE"
        else
            tail -n 100 "$LOG_FILE"
        fi
    elif [ "${1:-}" = "-f" ]; then
        "$JOURNALCTL" -u frps -f
    else
        "$JOURNALCTL" -u frps -n 100 --no-pager
    fi
}

# ---------- 配置查看与修改 ----------
do_config() {
    is_installed || { err "尚未安装 frps."; return 1; }
    echo "===== ${FRP_CONF} ====="
    cat "$FRP_CONF"
}

do_edit() {
    need_root || return 1
    is_installed || { err "尚未安装 frps."; return 1; }
    local editor="${EDITOR:-}"
    if [ -z "$editor" ]; then
        for e in vim vi nano; do
            command -v "$e" >/dev/null 2>&1 && { editor="$e"; break; }
        done
    fi
    [ -n "$editor" ] || { err "未找到编辑器(nano/vi/vim),请先安装或设置 EDITOR."; return 1; }

    local backup="${FRP_CONF}.bak-$(date +%Y%m%d%H%M%S)"
    cp -a "$FRP_CONF" "$backup"
    "$editor" "$FRP_CONF"

    if "$FRP_BIN" verify -c "$FRP_CONF"; then
        info "配置校验通过(备份: ${backup})."
        if svc_active; then
            if [ -t 0 ]; then
                confirm "立即重启 frps 使新配置生效?" && svc_action restart
            else
                warn "运行 frps restart 使新配置生效."
            fi
        fi
    else
        err "配置校验失败!"
        if [ -t 0 ] && confirm "恢复修改前的配置?"; then
            cp -a "$backup" "$FRP_CONF"
            info "已恢复原配置."
        else
            warn "已保留修改后的配置,备份在 ${backup},请修正后运行 frps restart."
        fi
        return 1
    fi
}

# ---------- 菜单 ----------
menu_header() {
    clear 2>/dev/null || true
    echo -e "${Green}================ frps 管理菜单 ================${Font}"
    if is_installed; then
        local state enabled
        svc_active && state="${Green}运行中${Font}" || state="${Red}已停止${Font}"
        svc_enabled && enabled="${Green}已开启${Font}" || enabled="${Yellow}已关闭${Font}"
        echo -e " 版本: v$(cur_version)   状态: ${state}   开机自启: ${enabled}"
    else
        echo -e " 状态: ${Yellow}未安装${Font}"
    fi
    echo -e "${Green}===============================================${Font}"
}

do_menu() {
    IN_MENU=1
    local choice
    while true; do
        menu_header
        echo "  1) 安装 frps"
        echo "  2) 卸载 frps"
        echo "  3) 升级 frps"
        echo "  4) 状态查询"
        echo "  5) 查看配置"
        echo "  6) 修改配置"
        echo "  7) 启动"
        echo "  8) 停止"
        echo "  9) 重启"
        echo " 10) 查看日志"
        echo " 11) 开机自启 开/关"
        echo "  0) 退出"
        echo -e "${Green}===============================================${Font}"
        printf "请选择 [0-11]: "
        read -r choice || break
        echo
        case "$choice" in
            1) do_install ;;
            2) do_uninstall ;;
            3) do_update ;;
            4) do_status ;;
            5) do_config ;;
            6) do_edit ;;
            7) svc_action start ;;
            8) svc_action stop ;;
            9) svc_action restart ;;
            10) do_log ;;
            11)
                need_root && {
                    if svc_enabled; then svc_action disable; else svc_action enable; fi
                }
                ;;
            0) break ;;
            *) warn "无效选择: ${choice}" ;;
        esac
        pause
    done
}

usage() {
    cat <<'EOF'
frps 管理命令
  frps                  打开管理菜单
  frps install [版本]   安装 frps(默认开机自启,自动生成随机 token/密码)
  frps uninstall [-y]   卸载 frps
  frps update [版本]    升级 frps(不填版本则查最新版)
  frps status           状态查询
  frps start            启动
  frps stop             停止
  frps restart          重启
  frps enable           设置开机自启
  frps disable          取消开机自启
  frps config           查看配置
  frps edit             修改配置(自动校验,提示重启)
  frps log [-f]         查看日志(-f 实时跟踪)
  frps version          查看版本
EOF
}

# ---------- 入口 ----------
case "${1:-menu}" in
    menu)
        if [ -t 0 ]; then do_menu; else usage; fi
        ;;
    install)   shift; do_install "${1:-}" ;;
    uninstall) shift; do_uninstall "${1:-}" ;;
    update)    shift; do_update "${1:-}" ;;
    status)    do_status ;;
    start|stop|restart|enable|disable) svc_action "$1" ;;
    config|show) do_config ;;
    edit)      do_edit ;;
    log)       shift; do_log "${1:-}" ;;
    version)   echo "frps v$(cur_version) (管理脚本内置版本 v${DEFAULT_VERSION})" ;;
    help|-h|--help) usage ;;
    *)
        err "未知命令: $1"
        usage
        exit 1
        ;;
esac

#!/bin/sh
# frps 一键安装:下载管理脚本到 /usr/local/bin/frps 并执行安装.
# 支持 systemd 与 OpenRC(Alpine);安装后在 SSH 中直接输入 frps 即可打开管理菜单.
set -eu
PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin:$HOME/bin:$PATH
export PATH

REPO="alay2022/frps"
MENU_BIN="${FRP_MENU_BIN:-/usr/local/bin/frps}"
# 下载源:官方优先,失败自动切换国内镜像.可用 FRP_MIRROR 指定单个镜像前缀
MIRRORS="${FRP_MIRROR:-} https://gh-proxy.com/ https://fastgit.cc/ https://ghproxy.imciel.com/ https://tvv.tw/"
if [ -n "${FRP_MIRROR:-}" ]; then
    MIRRORS="$FRP_MIRROR"
else
    MIRRORS="OFFICIAL https://gh-proxy.com/ https://fastgit.cc/ https://ghproxy.imciel.com/ https://tvv.tw/"
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "错误: 请使用 root 运行本脚本,或加 sudo 执行." >&2
    exit 1
fi

# Alpine 等系统默认没有 bash/curl,自动补装
if ! command -v bash >/dev/null 2>&1 || { ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; }; then
    if command -v apk >/dev/null 2>&1; then
        apk add --no-cache bash curl
    elif command -v apt-get >/dev/null 2>&1; then
        apt-get update && apt-get install -y bash curl
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y bash curl
    elif command -v yum >/dev/null 2>&1; then
        yum install -y bash curl
    fi
fi
command -v bash >/dev/null 2>&1 || { echo "错误: 未找到 bash,请先安装 bash." >&2; exit 1; }

download_frps_sh() {
    # download_frps_sh <输出文件>
    out="$1"
    for mirror in $MIRRORS; do
        [ "$mirror" = "OFFICIAL" ] && mirror=""
        if command -v curl >/dev/null 2>&1; then
            curl -fsSL --connect-timeout 10 --retry 2 -o "$out" "${mirror}https://raw.githubusercontent.com/${REPO}/master/frps.sh" && return 0
        elif command -v wget >/dev/null 2>&1; then
            wget -q --timeout=15 --tries=2 -O "$out" "${mirror}https://raw.githubusercontent.com/${REPO}/master/frps.sh" && return 0
        else
            echo "错误: 未找到 curl/wget,请先安装 curl." >&2
            return 1
        fi
        echo "下载失败(${mirror:-官方源}),尝试下一个源..." >&2
    done
    return 1
}

# 若同目录已有 frps.sh(本地克隆仓库时),直接使用,不走网络
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
mkdir -p "$(dirname "$MENU_BIN")"
if [ -f "${SCRIPT_DIR}/frps.sh" ]; then
    install -m 0755 "${SCRIPT_DIR}/frps.sh" "$MENU_BIN"
else
    TMP_FILE="$(mktemp)"
    trap 'rm -f "$TMP_FILE"' EXIT
    download_frps_sh "$TMP_FILE" || { echo "错误: frps.sh 下载失败,请检查网络后重试." >&2; exit 1; }
    bash -n "$TMP_FILE" || { echo "错误: 下载的 frps.sh 语法异常,已中止." >&2; exit 1; }
    install -m 0755 "$TMP_FILE" "$MENU_BIN"
fi

exec "$MENU_BIN" install "$@"

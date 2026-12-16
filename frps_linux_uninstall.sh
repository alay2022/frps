#!/bin/sh
# frps 一键卸载:优先调用已安装的管理命令 frps uninstall.
set -eu
PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin:$HOME/bin:$PATH
export PATH

REPO="alay2022/frps"
MENU_BIN="${FRP_MENU_BIN:-/usr/local/bin/frps}"
if [ -n "${FRP_MIRROR:-}" ]; then
    MIRRORS="$FRP_MIRROR"
else
    MIRRORS="OFFICIAL https://gh-proxy.com/ https://fastgit.cc/ https://ghproxy.imciel.com/ https://tvv.tw/"
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "错误: 请使用 root 运行本脚本,或加 sudo 执行." >&2
    exit 1
fi

if [ -x "$MENU_BIN" ]; then
    exec "$MENU_BIN" uninstall "$@"
fi

# 管理命令不存在时,临时下载 frps.sh 执行卸载(Alpine 先补 bash)
if ! command -v bash >/dev/null 2>&1 && command -v apk >/dev/null 2>&1; then
    apk add --no-cache bash curl
fi
command -v bash >/dev/null 2>&1 || { echo "错误: 未找到 bash,请先安装 bash." >&2; exit 1; }

SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
if [ -f "${SCRIPT_DIR}/frps.sh" ]; then
    exec bash "${SCRIPT_DIR}/frps.sh" uninstall "$@"
fi

TMP_FILE="$(mktemp)"
trap 'rm -f "$TMP_FILE"' EXIT
ok=0
for mirror in $MIRRORS; do
    [ "$mirror" = "OFFICIAL" ] && mirror=""
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --connect-timeout 10 --retry 2 -o "$TMP_FILE" "${mirror}https://raw.githubusercontent.com/${REPO}/master/frps.sh" && { ok=1; break; }
    elif command -v wget >/dev/null 2>&1; then
        wget -q --timeout=15 --tries=2 -O "$TMP_FILE" "${mirror}https://raw.githubusercontent.com/${REPO}/master/frps.sh" && { ok=1; break; }
    else
        echo "错误: 未找到 curl/wget,请先安装 curl." >&2
        exit 1
    fi
    echo "下载失败(${mirror:-官方源}),尝试下一个源..." >&2
done
[ "$ok" = "1" ] || { echo "错误: frps.sh 下载失败,请检查网络后重试." >&2; exit 1; }
bash "$TMP_FILE" uninstall "$@"

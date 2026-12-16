#!/usr/bin/env bash
# frps 一键安装:下载管理脚本到 /usr/local/bin/frps 并执行安装.
# 安装后在 SSH 中直接输入 frps 即可打开管理菜单.
set -euo pipefail
PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin:~/bin:$PATH
export PATH

REPO="alay2022/frps"
MENU_BIN="${FRP_MENU_BIN:-/usr/local/bin/frps}"
# 下载源:官方优先,失败自动切换国内镜像.可用 FRP_MIRROR 指定单个镜像前缀
MIRRORS=("" "https://gh-proxy.com/" "https://fastgit.cc/" "https://ghproxy.imciel.com/" "https://tvv.tw/")
if [ -n "${FRP_MIRROR:-}" ]; then
    MIRRORS=("$FRP_MIRROR")
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "错误: 请使用 root 运行本脚本,或加 sudo 执行." >&2
    exit 1
fi

# 若同目录已有 frps.sh(本地克隆仓库时),直接使用,不走网络
SCRIPT_DIR="$(dirname "$(readlink -f "$0")")"
if [ -f "${SCRIPT_DIR}/frps.sh" ]; then
    install -m 0755 "${SCRIPT_DIR}/frps.sh" "$MENU_BIN"
else
    TMP_FILE="$(mktemp)"
    trap 'rm -f "$TMP_FILE"' EXIT
    ok=0
    for mirror in "${MIRRORS[@]}"; do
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
    bash -n "$TMP_FILE" || { echo "错误: 下载的 frps.sh 语法异常,已中止." >&2; exit 1; }
    install -m 0755 "$TMP_FILE" "$MENU_BIN"
fi

exec "$MENU_BIN" install "$@"

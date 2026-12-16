#!/usr/bin/env bash
set -euo pipefail
PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin:~/bin
export PATH

# fonts color
Green="\033[32m"
Red="\033[31m"
Font="\033[0m"

# variable
FRP_NAME="frps"
FRP_PATH="/usr/local/frp"
SCRIPT_PATH="$(readlink -f "$0")"

# 必须以 root 运行
if [ "$(id -u)" -ne 0 ]; then
    echo -e "${Red}错误: 请使用 root 运行本脚本,或加 sudo 执行.${Font}" >&2
    exit 1
fi

# 确认卸载(会删除配置文件;加 -y 或 --yes 可跳过确认)
if [ "${1:-}" != "-y" ] && [ "${1:-}" != "--yes" ]; then
    printf "将停止 frps 并删除 %s 目录(含配置文件)和 systemd 服务,确认卸载? [y/N] " "$FRP_PATH"
    read -r answer
    case "$answer" in
        y | Y | yes | YES) ;;
        *)
            echo "已取消."
            exit 0
            ;;
    esac
fi

# 停止并禁用 frps 服务(服务不存在时不报错)
systemctl stop "$FRP_NAME" 2>/dev/null || true
systemctl disable "$FRP_NAME" 2>/dev/null || true

# 删除 frps 程序目录和服务文件(兼容旧版 /lib 路径)
rm -rf "$FRP_PATH"
rm -f "/etc/systemd/system/${FRP_NAME}.service" "/lib/systemd/system/${FRP_NAME}.service"
systemctl daemon-reload
systemctl reset-failed "$FRP_NAME" 2>/dev/null || true

# 删除卸载脚本自身(绝对路径)
rm -f "$SCRIPT_PATH"

echo -e "${Green}============================${Font}"
echo -e "${Green}卸载成功,相关文件已清理完毕!${Font}"
echo -e "${Green}============================${Font}"

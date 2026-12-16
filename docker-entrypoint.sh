#!/bin/sh
set -eu

CONFIG="/frp/frps.toml"

# 拒绝使用占位符凭据启动,避免默认弱口令暴露到公网.
# 请挂载自己的 frps.toml,并把 CHANGE_ME_TOKEN / CHANGE_ME_PASSWORD 改为随机字符串.
if [ -f "$CONFIG" ] && grep -q "CHANGE_ME" "$CONFIG"; then
    echo "错误: ${CONFIG} 中仍包含占位符 CHANGE_ME_TOKEN / CHANGE_ME_PASSWORD." >&2
    echo "请先把 token 和面板密码改为自己的随机字符串,再启动容器." >&2
    exit 1
fi

exec "$@"

#!/usr/bin/env bash
set -euo pipefail
PATH=/bin:/sbin:/usr/bin:/usr/sbin:/usr/local/bin:/usr/local/sbin:~/bin
export PATH

# fonts color
Green="\033[32m"
Red="\033[31m"
Font="\033[0m"

# variable
FRP_VERSION="${FRP_VERSION:-0.72.1}"
REPO="alay2022/frps"
FRP_NAME="frps"
FRP_PATH="/usr/local/frp"
SERVICE_PATH="/etc/systemd/system/${FRP_NAME}.service"
SCRIPT_PATH="$(readlink -f "$0")"
# 下载源:官方优先,失败自动切换国内镜像.可用环境变量 FRP_MIRROR 指定单个镜像前缀,例如:
#   FRP_MIRROR="https://gh-proxy.com/" ./frps_linux_install.sh
MIRRORS=("" "https://gh-proxy.com/" "https://fastgit.cc/" "https://ghproxy.imciel.com/" "https://tvv.tw/")
if [ -n "${FRP_MIRROR:-}" ]; then
    MIRRORS=("$FRP_MIRROR")
fi

die() {
    echo -e "${Red}错误: $*${Font}" >&2
    exit 1
}

# 必须以 root 运行(写入 /usr/local 和 systemd 目录)
[ "$(id -u)" -eq 0 ] || die "请使用 root 运行本脚本,或加 sudo 执行."

command -v systemctl >/dev/null 2>&1 || die "未检测到 systemctl,本脚本仅支持 systemd 系统."

# check existing install
if [ -f "${FRP_PATH}/${FRP_NAME}" ] || [ -f "${FRP_PATH}/${FRP_NAME}.toml" ] \
    || [ -f "$SERVICE_PATH" ] || [ -f "/lib/systemd/system/${FRP_NAME}.service" ]; then
    echo -e "${Green}=========================================================================${Font}"
    echo -e "${Red}检查到服务器已安装 ${FRP_NAME},已退出脚本.${Font}"
    echo -e "${Green}如需重装,请先运行卸载脚本,或手动删除以下文件后重试:${Font}"
    echo -e "${Red}  ${FRP_PATH}/${FRP_NAME}${Font}"
    echo -e "${Red}  ${FRP_PATH}/${FRP_NAME}.toml${Font}"
    echo -e "${Red}  ${SERVICE_PATH}${Font}"
    echo -e "${Green}=========================================================================${Font}"
    exit 2
fi

# check arch
case "$(uname -m)" in
    x86_64)          PLATFORM="amd64" ;;
    aarch64 | arm64) PLATFORM="arm64" ;;
    armv7l | armv7)  PLATFORM="arm" ;;
    armv6l)          PLATFORM="arm_hf" ;;
    riscv64)         PLATFORM="riscv64" ;;
    loongarch64)     PLATFORM="loong64" ;;
    *) die "不支持的 CPU 架构: $(uname -m)" ;;
esac

# check pkg:只需要 curl 或 wget 之一,以及 tar
if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
    if command -v apt-get >/dev/null 2>&1; then
        apt-get update && apt-get install -y curl
    elif command -v dnf >/dev/null 2>&1; then
        dnf install -y curl
    elif command -v yum >/dev/null 2>&1; then
        yum install -y curl
    elif command -v apk >/dev/null 2>&1; then
        apk add --no-cache curl
    else
        die "未找到 curl/wget,且无法自动安装,请先手动安装 curl."
    fi
fi
command -v tar >/dev/null 2>&1 || die "未找到 tar,请先安装 tar."

# download:依次尝试各下载源,任一成功即返回
download() {
    local url="$1" out="$2" mirror
    for mirror in "${MIRRORS[@]}"; do
        if command -v curl >/dev/null 2>&1; then
            if curl -fsSL --connect-timeout 10 --retry 2 -o "$out" "${mirror}${url}"; then
                return 0
            fi
        else
            if wget -q --timeout=15 --tries=2 -O "$out" "${mirror}${url}"; then
                return 0
            fi
        fi
        echo -e "${Red}下载失败(${mirror:-官方源}): ${url},尝试下一个源...${Font}" >&2
    done
    return 1
}

FILE_NAME="frp_${FRP_VERSION}_linux_${PLATFORM}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo -e "${Green}正在下载 frp v${FRP_VERSION} (${PLATFORM})...${Font}"
download "https://github.com/fatedier/frp/releases/download/v${FRP_VERSION}/${FILE_NAME}.tar.gz" \
    "${TMP_DIR}/${FILE_NAME}.tar.gz" || die "frp 压缩包下载失败,请检查网络后重试."

# 校验 sha256(上游 release 提供 frp_sha256_checksums.txt)
if download "https://github.com/fatedier/frp/releases/download/v${FRP_VERSION}/frp_sha256_checksums.txt" \
        "${TMP_DIR}/frp_sha256_checksums.txt"; then
    EXPECTED="$(awk -v f="${FILE_NAME}.tar.gz" '$2 == f {print $1}' "${TMP_DIR}/frp_sha256_checksums.txt")"
    [ -n "$EXPECTED" ] || die "校验文件中未找到 ${FILE_NAME}.tar.gz,已中止安装."
    if command -v sha256sum >/dev/null 2>&1; then
        ACTUAL="$(sha256sum "${TMP_DIR}/${FILE_NAME}.tar.gz" | awk '{print $1}')"
    else
        ACTUAL="$(shasum -a 256 "${TMP_DIR}/${FILE_NAME}.tar.gz" | awk '{print $1}')"
    fi
    [ "$ACTUAL" = "$EXPECTED" ] || die "sha256 校验不通过,文件可能损坏或被篡改,已中止安装."
    echo -e "${Green}sha256 校验通过.${Font}"
else
    die "校验文件下载失败,为安全起见已中止安装."
fi

download "https://raw.githubusercontent.com/${REPO}/master/${FRP_NAME}.toml" \
    "${TMP_DIR}/${FRP_NAME}.toml" || die "frps.toml 下载失败,请检查网络后重试."

tar -xzf "${TMP_DIR}/${FILE_NAME}.tar.gz" -C "$TMP_DIR"
[ -f "${TMP_DIR}/${FILE_NAME}/${FRP_NAME}" ] || die "压缩包中未找到 ${FRP_NAME} 二进制文件."

# 生成随机 token 和面板密码,替换配置中的占位符,避免默认弱口令暴露
rand_str() {
    head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' | cut -c1-32
}
FRP_TOKEN="$(rand_str)"
FRP_PASSWORD="$(rand_str)"
sed -i "s/CHANGE_ME_TOKEN/${FRP_TOKEN}/; s/CHANGE_ME_PASSWORD/${FRP_PASSWORD}/" "${TMP_DIR}/${FRP_NAME}.toml"
grep -q "CHANGE_ME" "${TMP_DIR}/${FRP_NAME}.toml" && die "配置占位符替换失败,已中止安装."

mkdir -p "$FRP_PATH"
install -m 0755 "${TMP_DIR}/${FILE_NAME}/${FRP_NAME}" "${FRP_PATH}/${FRP_NAME}"
install -m 0600 "${TMP_DIR}/${FRP_NAME}.toml" "${FRP_PATH}/${FRP_NAME}.toml"

# 启动前校验配置
"${FRP_PATH}/${FRP_NAME}" verify -c "${FRP_PATH}/${FRP_NAME}.toml" \
    || die "frps.toml 配置校验失败,请检查 ${FRP_PATH}/${FRP_NAME}.toml"

# 配置 frps.service(与仓库中的 frps.service 保持一致)
cat >"$SERVICE_PATH" <<'EOF'
[Unit]
Description=Frp Server Service
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=/usr/local/frp
ExecStart=/usr/local/frp/frps -c /usr/local/frp/frps.toml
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

systemctl daemon-reload
systemctl enable --now "$FRP_NAME"

if ! systemctl is-active --quiet "$FRP_NAME"; then
    die "frps 启动失败,请运行 journalctl -u ${FRP_NAME} -e 查看日志."
fi

# clean:删除安装脚本自身(绝对路径,不会误删其他文件)
rm -f "$SCRIPT_PATH"

echo -e "${Green}====================================================================${Font}"
echo -e "${Green}frps v${FRP_VERSION} 安装成功并已启动(开机自启).${Font}"
echo -e "${Green}请妥善保存以下随机生成的凭据,frpc 端需填写相同的 token:${Font}"
echo -e "${Red}  auth.token       = ${FRP_TOKEN}${Font}"
echo -e "${Red}  面板密码(admin)  = ${FRP_PASSWORD}${Font}"
echo -e "${Green}配置文件: ${FRP_PATH}/${FRP_NAME}.toml(修改后执行 systemctl restart ${FRP_NAME} 生效)${Font}"
echo -e "${Green}管理面板默认仅监听 127.0.0.1:5011,如需远程访问请改 webServer.addr 并限制防火墙来源.${Font}"
echo -e "${Green}请在防火墙/安全组放行: 5010/tcp、5010/udp(QUIC)、80/tcp、443/tcp.${Font}"
echo -e "${Green}====================================================================${Font}"

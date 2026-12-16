FROM alpine:3.22
LABEL maintainer="alay2022"
LABEL org.opencontainers.image.title="frps"
LABEL org.opencontainers.image.source="https://github.com/alay2022/frps"

ARG VERSION=0.72.1
# buildx 自动传入:amd64 / arm64 / arm
ARG TARGETARCH
ARG TARGETVARIANT
ENV TZ=Asia/Shanghai

RUN apk add --no-cache tzdata ca-certificates \
    && ln -snf /usr/share/zoneinfo/${TZ} /etc/localtime \
    && echo ${TZ} > /etc/timezone

RUN set -eu; \
    case "${TARGETARCH}" in \
        amd64) PLATFORM=amd64 ;; \
        arm64) PLATFORM=arm64 ;; \
        arm)   PLATFORM=arm ;; \
        *) echo "unsupported arch: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    FILE="frp_${VERSION}_linux_${PLATFORM}.tar.gz"; \
    BASE="https://github.com/fatedier/frp/releases/download/v${VERSION}"; \
    wget -q "${BASE}/${FILE}"; \
    wget -q "${BASE}/frp_sha256_checksums.txt"; \
    grep " ${FILE}\$" frp_sha256_checksums.txt | sha256sum -c -; \
    tar xzf "${FILE}"; \
    mkdir -p /frp; \
    mv "frp_${VERSION}_linux_${PLATFORM}/frps" /frp/frps; \
    rm -rf "${FILE}" frp_sha256_checksums.txt "frp_${VERSION}_linux_${PLATFORM}"

# 仓库自带配置(token/面板密码为占位符,entrypoint 会拒绝以占位符启动,必须挂载自己的配置或修改)
COPY frps.toml /frp/frps.toml
COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
RUN chmod +x /usr/local/bin/docker-entrypoint.sh /frp/frps

WORKDIR /frp
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["/frp/frps", "-c", "/frp/frps.toml"]

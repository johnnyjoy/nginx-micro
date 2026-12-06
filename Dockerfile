# syntax=docker/dockerfile:1

################################################################################
# GLOBAL BUILD ARGS
################################################################################

ARG NGINX_VERSION=1.30.8
ARG OPENSSL_VERSION=4.1.1

# Build-stage base, pinned by multi-arch index digest so builds are
# reproducible. musl, zlib and PCRE2 from this image are statically linked into
# nginx, so refresh the digest on every release, at least monthly, and promptly
# on musl/zlib/PCRE2 advisories:
#   docker buildx imagetools inspect alpine:edge   # use the top-level Digest
ARG ALPINE_IMAGE=alpine:edge@sha256:020dfcbaaf4cc1078bf2d9c7ba31a8466e334061dcd2f248001d68f79e52c000

ARG CFLAGS="-flto=auto -fmerge-all-constants -fno-unwind-tables -fuse-linker-plugin -Os -ffunction-sections -fdata-sections -fno-ident -fno-asynchronous-unwind-tables -fstack-protector-strong -fPIE -Wno-cast-function-type"
ARG LDFLAGS="-flto=auto -fuse-linker-plugin -static-pie -s -Wl,--gc-sections -Wl,-z,relro -Wl,-z,now -Wl,--build-id=none -Wl,--no-eh-frame-hdr"

################################################################################
# FETCH: download/verify nginx and openssl
################################################################################
FROM ${ALPINE_IMAGE} AS fetch

ARG NGINX_VERSION
ARG OPENSSL_VERSION

RUN apk add --no-cache wget tar gnupg

WORKDIR /build

# Vendored release-signing public keys (reviewed in git; see keys/README.md).
# Imported locally so the build never trusts keys fetched from an artifact's
# own origin at build time.
COPY keys/ /tmp/keys/

# OpenSSL: pin the SHA-256 AND verify the detached PGP signature against the
# vendored OpenSSL release key. Update OPENSSL_CHECKSUM whenever OPENSSL_VERSION
# changes (download the signed asset, verify, then `sha256sum`). The checksum
# below is for OpenSSL 4.1.1.
ARG OPENSSL_CHECKSUM="cb6a1080edd2f71fd0cf785d57df479fe67998aa166151f407cb50e50db8fc62"
ARG OPENSSL_GPG_FINGERPRINT="B146647E45A7B33947AB226B2A2C87D161692D40"
RUN set -eux; \
    wget -O openssl.tar.gz "https://github.com/openssl/openssl/releases/download/openssl-${OPENSSL_VERSION}/openssl-${OPENSSL_VERSION}.tar.gz"; \
    wget -O openssl.tar.gz.asc "https://github.com/openssl/openssl/releases/download/openssl-${OPENSSL_VERSION}/openssl-${OPENSSL_VERSION}.tar.gz.asc"; \
    if [ -n "${OPENSSL_CHECKSUM}" ]; then \
        echo "${OPENSSL_CHECKSUM}  openssl.tar.gz" | sha256sum -c -; \
    fi; \
    export GNUPGHOME="$(mktemp -d)"; \
    gpg --batch --import /tmp/keys/openssl.key; \
    gpg --batch --status-fd 1 --verify openssl.tar.gz.asc openssl.tar.gz > /tmp/openssl-gpg.status; \
    sig_primary="$(awk '/^\[GNUPG:\] VALIDSIG/ { print $NF }' /tmp/openssl-gpg.status)"; \
    echo "openssl tarball signed by primary key: ${sig_primary:-<none>}"; \
    [ "${sig_primary}" = "${OPENSSL_GPG_FINGERPRINT}" ] || \
      { echo "ERROR: openssl signature is not from the pinned key (${sig_primary:-none})" >&2; exit 1; }; \
    mkdir openssl; \
    tar xzf openssl.tar.gz -C openssl --strip-components=1

WORKDIR /build

# Pinned PRIMARY fingerprints of the accepted nginx release signers (keys are
# vendored in keys/ and reviewed in git; see keys/README.md for provenance).
ARG NGINX_GPG_FINGERPRINTS="43387825DDB1BB97EC36BA5D007C8D7C15D87369 8540A6F18833A80E9C1653A42FD21310B49F6B46 D6786CE303D9A9022998DC6CC8464D549AF75C0A 13C82A63B603576156E30A4EA0EA981B66B0D967"

# Pinned tarball SHA-256 for byte-for-byte reproducibility. MUST be updated
# whenever NGINX_VERSION changes: download the signed release asset, verify its
# PGP signature, then record `sha256sum nginx-<version>.tar.gz`. The value below
# is for nginx 1.30.8. Set to "" to disable the checksum gate (not recommended).
ARG NGINX_CHECKSUM="f867314ada32e717b949930859656c48a72dc6657aec598db58af2f98a40e1c1"

# nginx: download the official signed release ASSETS from the nginx GitHub
# releases (NOT the /archive/ auto-generated tarballs, which have no .asc and
# unstable checksums), optionally checksum-pin, then verify the PGP signature
# against the locally vendored keys and assert it was made by a pinned signer.
RUN set -eux; \
    wget -O nginx.tar.gz "https://github.com/nginx/nginx/releases/download/release-${NGINX_VERSION}/nginx-${NGINX_VERSION}.tar.gz"; \
    wget -O nginx.tar.gz.asc "https://github.com/nginx/nginx/releases/download/release-${NGINX_VERSION}/nginx-${NGINX_VERSION}.tar.gz.asc"; \
    if [ -n "${NGINX_CHECKSUM}" ]; then \
        echo "${NGINX_CHECKSUM}  nginx.tar.gz" | sha256sum -c -; \
    fi; \
    export GNUPGHOME="$(mktemp -d)"; \
    gpg --batch --import /tmp/keys/nginx_signing.key /tmp/keys/arut.key /tmp/keys/pluknet.key /tmp/keys/thresh.key; \
    gpg --batch --status-fd 1 --verify nginx.tar.gz.asc nginx.tar.gz > /tmp/gpg.status; \
    sig_primary="$(awk '/^\[GNUPG:\] VALIDSIG/ { print $NF }' /tmp/gpg.status)"; \
    echo "nginx tarball signed by primary key: ${sig_primary:-<none>}"; \
    case " ${NGINX_GPG_FINGERPRINTS} " in \
      *" ${sig_primary} "*) echo "OK: signature from a pinned nginx key" ;; \
      *) echo "ERROR: nginx signature is not from a pinned key (${sig_primary:-none})" >&2; exit 1 ;; \
    esac; \
    mkdir nginx; \
    tar xzf nginx.tar.gz -C nginx --strip-components=1

################################################################################
# BUILD DEPS: all static, pcre2, zlib
################################################################################
FROM ${ALPINE_IMAGE} AS build-deps

ARG NGINX_VERSION
ARG OPENSSL_VERSION
ARG CFLAGS
ARG LDFLAGS

# Everything here comes from Alpine main/community; musl, zlib and PCRE2 end up
# statically linked into nginx, so their exact versions go into the build log.
RUN apk add --no-cache gcc musl-dev linux-headers make binutils \
      pcre2-dev pcre2-static zlib-dev zlib-static perl && \
    apk info -v 2>/dev/null | grep -E '^(musl|zlib|pcre2|gcc|binutils)-[0-9]' | sort

COPY --from=fetch /build /build

# Build minimal passwd and group to support user nginx (optional, but recommended)
RUN echo 'nginx:x:101:101:nginx:/nonexistent:/sbin/nologin' > /nginx.passwd && \
    echo 'nginx:x:101:' > /nginx.group

################################################################################
# BUILD OPENSSL (exact, robust, static, per-platform)
################################################################################
FROM build-deps AS build-openssl

ARG OPENSSL_VERSION
ARG CFLAGS
ARG LDFLAGS

WORKDIR /build/openssl

# Add logic for target arch (for multi-platform builds)
ARG TARGETARCH
ENV TARGETARCH=${TARGETARCH}
ARG TARGETPLATFORM
ENV TARGETPLATFORM=${TARGETPLATFORM}

# EXTRA_CONF carries per-arch Configure quirks. On riscv64, OpenSSL 4.0.x's MD5
# assembly glue (crypto/md5/md5_riscv.c) references the public MD5_CTX type, which
# `no-deprecated` compiles out -> "unknown type name 'MD5_CTX'". Disabling asm on
# riscv64 skips that broken glue (riscv64 is emulated/slow anyway, so the asm
# optimization is irrelevant there). All other arches keep asm enabled.
#
# `--api=4.0` (rather than `no-deprecated`): OpenSSL 4.1 deprecates
# X509_check_host(), which nginx stable still calls for proxy_ssl_verify, so
# `no-deprecated` breaks the nginx build. --api=4.0 keeps only the 4.1-era
# deprecations; everything deprecated in 4.0 and earlier stays compiled out.
# Revisit when nginx stops calling X509_check_host().
RUN EXTRA_CONF=""; \
    case "$TARGETPLATFORM" in \
      "linux/amd64")   CONF=linux-x86_64 ;;  \
      "linux/386")     CONF=linux-x86 ;;     \
      "linux/arm/v6")  CONF=linux-armv4 ;;   \
      "linux/arm/v7")  CONF=linux-armv4 ;;   \
      "linux/arm64")   CONF=linux-aarch64 ;; \
      "linux/ppc64le") CONF=linux-ppc64le ;; \
      "linux/s390x")   CONF=linux64-s390x ;; \
      "linux/riscv64") CONF=linux64-riscv64; EXTRA_CONF="no-asm" ;; \
      *) echo "Unsupported platform: $TARGETPLATFORM" && exit 1 ;; \
    esac && \
    echo "Configuring for $CONF ${EXTRA_CONF}" && \
    ./Configure ${CONF} ${EXTRA_CONF} \
        --prefix=/usr \
        no-cms \
        no-md2 \
        no-md4 \
        no-mdc2 \
        no-seed \
        no-bf \
        no-cast \
        no-des \
        no-sm2 \
        no-sm3 \
        no-sm4 \
        no-rc2 \
        no-rc4 \
        no-idea \
        no-aria \
        no-camellia \
        no-whirlpool \
        no-rmd160 \
        no-shared \
        no-tests \
        no-ssl3 \
        no-ssl3-method \
        no-srp \
        no-psk \
        no-weak-ssl-ciphers \
        no-comp \
        no-zlib \
        no-dynamic-engine \
        no-engine \
        no-dso \
        no-async \
        no-filenames \
        no-docs \
        --api=4.0 \
        no-apps \
        no-dtls \
        no-srtp \
        no-ct \
        no-ts \
        no-cmp \
        no-nextprotoneg \
        no-ec2m \
        no-legacy \
        no-autoload-config \
        no-ui-console \
        no-tls1 \
        no-tls1-method \
        no-tls1_1 \
        no-tls1_1-method \
        no-dsa \
        no-scrypt \
        no-siphash \
        no-ocb \
        no-siv \
        no-rfc3779 \
        no-ssl-trace \
        no-uplink \
        no-http \
        no-padlockeng \
        no-afalgeng \
        no-gost \
        no-sm2-precomp \
        --with-rand-seed=devrandom && \
    make -j"$(nproc)" && \
    make install_sw

################################################################################
# BUILD NGINX Micro (no gzip, no ssl)
################################################################################
FROM build-deps AS build-micro

ARG NGINX_VERSION CFLAGS LDFLAGS

WORKDIR /build/nginx

RUN ./configure \
    --sbin-path=/nginx \
    --pid-path="/tmp/nginx.pid" \
    --lock-path="/tmp/nginx.lock" \
    --http-client-body-temp-path=/tmp/client_body \
    --http-proxy-temp-path=/tmp/proxy \
    --http-fastcgi-temp-path=/tmp/fastcgi \
    --http-uwsgi-temp-path=/tmp/uwsgi \
    --http-scgi-temp-path=/tmp/scgi \
    --error-log-path="/dev/stdout" \
    --http-log-path="/dev/stdout" \
    --conf-path=/conf/nginx.conf \
    --prefix="/" \
    --with-cc-opt="$CFLAGS" \
    --with-ld-opt="$LDFLAGS" \
    --with-pcre \
    --with-pcre-jit \
    --with-threads \
    --with-file-aio \
    --with-http_realip_module \
    --without-select_module \
    --without-poll_module \
    --without-http_charset_module \
    --without-http_auth_basic_module \
    --without-http_browser_module \
    --without-http_map_module \
    --without-http_autoindex_module \
    --without-http_geo_module \
    --without-http_split_clients_module \
    --without-http_userid_module \
    --without-http_empty_gif_module \
    --without-http_referer_module \
    --without-http_proxy_module \
    --without-http_uwsgi_module \
    --without-http_scgi_module \
    --without-http_ssi_module \
    --without-http_gzip_module \
    --without-http_memcached_module \
    --without-http_mirror_module \
    --without-http_upstream_hash_module \
    --without-http_upstream_ip_hash_module \
    --without-http_upstream_least_conn_module \
    --without-http_upstream_random_module \
    --without-http_upstream_keepalive_module \
    --without-http_upstream_zone_module \
    --without-http-cache && \
    make -j"$(nproc)" && \
    cp objs/nginx /nginx && \
    strip --strip-all /nginx

################################################################################
# BUILD NGINX Gzip (no SSL)
################################################################################
FROM build-deps AS build-gzip
 
ARG NGINX_VERSION CFLAGS LDFLAGS

WORKDIR /build/nginx

RUN ./configure \
    --sbin-path=/nginx \
    --pid-path="/tmp/nginx.pid" \
    --lock-path="/tmp/nginx.lock" \
    --http-client-body-temp-path=/tmp/client_body \
    --http-proxy-temp-path=/tmp/proxy \
    --http-fastcgi-temp-path=/tmp/fastcgi \
    --http-uwsgi-temp-path=/tmp/uwsgi \
    --http-scgi-temp-path=/tmp/scgi \
    --error-log-path="/dev/stdout" \
    --http-log-path="/dev/stdout" \
    --conf-path=/conf/nginx.conf \
    --prefix="/" \
    --with-cc-opt="$CFLAGS" \
    --with-ld-opt="$LDFLAGS" \
    --with-pcre \
    --with-pcre-jit \
    --with-threads \
    --with-file-aio \
    --with-http_realip_module \
    --without-select_module \
    --without-poll_module \
    --with-http_gunzip_module \
    --with-http_gzip_static_module \
    --without-http_charset_module \
    --without-http_auth_basic_module \
    --without-http_browser_module \
    --without-http_map_module \
    --without-http_autoindex_module \
    --without-http_geo_module \
    --without-http_split_clients_module \
    --without-http_userid_module \
    --without-http_empty_gif_module \
    --without-http_referer_module \
    --without-http_proxy_module \
    --without-http_uwsgi_module \
    --without-http_scgi_module \
    --without-http_ssi_module \
    --without-http_memcached_module \
    --without-http_mirror_module \
    --without-http_upstream_hash_module \
    --without-http_upstream_ip_hash_module \
    --without-http_upstream_least_conn_module \
    --without-http_upstream_random_module \
    --without-http_upstream_keepalive_module \
    --without-http_upstream_zone_module \
    --without-http-cache && \
    make -j"$(nproc)" && \
    cp objs/nginx /nginx && \
    strip --strip-all /nginx

################################################################################
# BUILD NGINX SSI (includes gzip)
################################################################################
FROM build-deps AS build-ssi

ARG NGINX_VERSION CFLAGS LDFLAGS

WORKDIR /build/nginx

RUN ./configure \
    --sbin-path=/nginx \
    --pid-path="/tmp/nginx.pid" \
    --lock-path="/tmp/nginx.lock" \
    --http-client-body-temp-path=/tmp/client_body \
    --http-proxy-temp-path=/tmp/proxy \
    --http-fastcgi-temp-path=/tmp/fastcgi \
    --http-uwsgi-temp-path=/tmp/uwsgi \
    --http-scgi-temp-path=/tmp/scgi \
    --error-log-path="/dev/stdout" \
    --http-log-path="/dev/stdout" \
    --conf-path=/conf/nginx.conf \
    --prefix="/" \
    --with-cc-opt="$CFLAGS" \
    --with-ld-opt="$LDFLAGS" \
    --with-pcre \
    --with-pcre-jit \
    --with-threads \
    --with-file-aio \
    --with-http_realip_module \
    --without-select_module \
    --without-poll_module \
    --with-http_gunzip_module \
    --with-http_gzip_static_module \
    --without-http_charset_module \
    --without-http_auth_basic_module \
    --without-http_browser_module \
    --without-http_map_module \
    --without-http_autoindex_module \
    --without-http_geo_module \
    --without-http_split_clients_module \
    --without-http_userid_module \
    --without-http_empty_gif_module \
    --without-http_referer_module \
    --without-http_proxy_module \
    --without-http_uwsgi_module \
    --without-http_scgi_module \
    --without-http_memcached_module \
    --without-http_mirror_module \
    --without-http_upstream_hash_module \
    --without-http_upstream_ip_hash_module \
    --without-http_upstream_least_conn_module \
    --without-http_upstream_random_module \
    --without-http_upstream_keepalive_module \
    --without-http_upstream_zone_module \
    --without-http-cache && \
    make -j"$(nproc)" && \
    cp objs/nginx /nginx && \
    strip --strip-all /nginx

################################################################################
# BUILD NGINX SSL (includes gzip)
################################################################################
FROM build-openssl AS build-ssl

ARG NGINX_VERSION OPENSSL_VERSION CFLAGS LDFLAGS

WORKDIR /build/nginx

RUN ./configure \
    --sbin-path=/nginx \
    --pid-path="/tmp/nginx.pid" \
    --lock-path="/tmp/nginx.lock" \
    --http-client-body-temp-path=/tmp/client_body \
    --http-proxy-temp-path=/tmp/proxy \
    --http-fastcgi-temp-path=/tmp/fastcgi \
    --http-uwsgi-temp-path=/tmp/uwsgi \
    --http-scgi-temp-path=/tmp/scgi \
    --error-log-path="/dev/stdout" \
    --http-log-path="/dev/stdout" \
    --conf-path=/conf/nginx.conf \
    --prefix="/" \
    --with-cc-opt="$CFLAGS" \
    --with-ld-opt="$LDFLAGS" \
    --with-pcre \
    --with-pcre-jit \
    --with-threads \
    --with-file-aio \
    --with-http_realip_module \
    --with-http_ssl_module \
    --with-http_gunzip_module \
    --with-http_gzip_static_module \
    --with-http_v2_module \
    --with-http_v3_module \
    --with-http_auth_request_module \
    --without-select_module \
    --without-poll_module \
    --without-http_charset_module \
    --without-http_browser_module \
    --without-http_map_module \
    --without-http_autoindex_module \
    --without-http_geo_module \
    --without-http_split_clients_module \
    --without-http_userid_module \
    --without-http_empty_gif_module \
    --without-http_referer_module \
    --without-http_uwsgi_module \
    --without-http_scgi_module \
    --without-http_ssi_module \
    --without-http_memcached_module \
    --without-http_mirror_module \
    --without-http_upstream_hash_module \
    --without-http_upstream_ip_hash_module \
    --without-http_upstream_least_conn_module \
    --without-http_upstream_random_module \
    --without-http_upstream_zone_module && \
    make -j"$(nproc)" && \
    cp objs/nginx /nginx && \
    strip --strip-all /nginx

################################################################################
# UPX: compress each binary in its own stage so the plain images never wait on
# (or lose cache to) compression. --best --lzma is within ~0.5% of
# --ultra-brute's size at a small fraction of its time.
# These stages are only built for UPX_PLATFORMS in docker-bake.hcl. There is no
# fallback: a -upx image is always really compressed, or the build fails.
################################################################################
FROM build-micro AS upx-micro
RUN apk add --no-cache upx && upx --best --lzma /nginx -o /nginx-upx

FROM build-gzip AS upx-gzip
RUN apk add --no-cache upx && upx --best --lzma /nginx -o /nginx-upx

FROM build-ssi AS upx-ssi
RUN apk add --no-cache upx && upx --best --lzma /nginx -o /nginx-upx

FROM build-ssl AS upx-ssl
RUN apk add --no-cache upx && upx --best --lzma /nginx -o /nginx-upx

################################################################################
# SKELETON: /tmp holds every runtime-writable path (pid, lock, temp files).
# scratch has no shell/mkdir at runtime, so the directory is pre-created here.
#   /skel/tmp       root-owned 1777, for the variants started as root
#   /skel/tmp-101   owned by uid 101, 0700, for the unprivileged variants
# Mounting a tmpfs on /tmp makes any variant work with a read-only rootfs.
################################################################################
FROM ${ALPINE_IMAGE} AS skel
RUN mkdir -p /skel/tmp /skel/tmp-101 && chmod 1777 /skel/tmp && \
    chown 101:101 /skel/tmp-101 && chmod 0700 /skel/tmp-101

################################################################################
# Minimal /etc/passwd, /etc/group
################################################################################
FROM scratch AS nginx-user

ARG NGINX_VERSION

ARG VCS_REF=""
ARG BUILD_DATE=""

LABEL org.opencontainers.image.authors="James Dornan <james@catch22.com>" \
      org.opencontainers.image.title="nginx-micro" \
      org.opencontainers.image.description="Statically linked nginx in a FROM scratch image" \
      org.opencontainers.image.source="https://github.com/johnnyjoy/nginx-micro" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${NGINX_VERSION}" \
      org.opencontainers.image.revision="${VCS_REF}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.opencontainers.image.base.name="scratch"

COPY --from=build-deps /nginx.passwd /etc/passwd
COPY --from=build-deps /nginx.group /etc/group

COPY conf /conf
COPY --from=skel /skel/tmp /tmp

EXPOSE 80
# nginx treats SIGQUIT as graceful shutdown (drain in-flight connections);
# Docker's default SIGTERM is nginx "fast shutdown" and drops connections.
STOPSIGNAL SIGQUIT
CMD ["/nginx", "-g", "daemon off;"]
################################################################################
# FINAL Nginx Micro
################################################################################
FROM nginx-user AS micro

COPY --from=build-micro /nginx /nginx
################################################################################
# FINAL Nginx Micro Upx
################################################################################
FROM nginx-user AS micro-upx

COPY --from=upx-micro /nginx-upx /nginx
################################################################################
# FINAL Nginx Gzip
################################################################################
FROM nginx-user AS gzip

COPY --from=build-gzip /nginx /nginx
################################################################################
# FINAL Nginx Gzip Upx
################################################################################
FROM nginx-user AS gzip-upx

COPY --from=upx-gzip /nginx-upx /nginx
################################################################################
# FINAL Nginx SSI
################################################################################
FROM nginx-user AS ssi

COPY --from=build-ssi /nginx /nginx
################################################################################
# FINAL Nginx SSI Upx
################################################################################
FROM nginx-user AS ssi-upx

COPY --from=upx-ssi /nginx-upx /nginx
################################################################################
# FINAL Nginx SSL
################################################################################
FROM nginx-user AS ssl

COPY --from=build-ssl /nginx /nginx

# 443/tcp for HTTP/1.1 + HTTP/2; 443/udp for HTTP/3 (QUIC).
EXPOSE 443 443/udp
################################################################################
# FINAL Nginx SSL Upx
################################################################################
FROM nginx-user AS ssl-upx

COPY --from=upx-ssl /nginx-upx /nginx

# 443/tcp for HTTP/1.1 + HTTP/2; 443/udp for HTTP/3 (QUIC).
EXPOSE 443 443/udp
################################################################################
# UNPRIVILEGED base: runs as UID 101, binds high ports, writable state in /tmp.
# Reuses the SSL binary (it carries the proxy/TLS/H2/H3 modules) and only swaps
# the bundled config + ownership so the whole process tree runs rootless.
################################################################################
FROM scratch AS nginx-user-unprivileged

ARG NGINX_VERSION

ARG VCS_REF=""
ARG BUILD_DATE=""

LABEL org.opencontainers.image.authors="James Dornan <james@catch22.com>" \
      org.opencontainers.image.title="nginx-micro" \
      org.opencontainers.image.description="Statically linked nginx in a FROM scratch image" \
      org.opencontainers.image.source="https://github.com/johnnyjoy/nginx-micro" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.version="${NGINX_VERSION}" \
      org.opencontainers.image.revision="${VCS_REF}" \
      org.opencontainers.image.created="${BUILD_DATE}" \
      org.opencontainers.image.base.name="scratch"

COPY --from=build-deps /nginx.passwd /etc/passwd
COPY --from=build-deps /nginx.group /etc/group

# Shared mime.types / fastcgi_params, then override nginx.conf with the
# unprivileged config (no "user" directive, high ports, /tmp paths).
COPY conf /conf
COPY conf-unprivileged/nginx.conf /conf/nginx.conf

# The only writable directory in the image, owned by uid 101.
COPY --from=skel --chown=101:101 /skel/tmp-101 /tmp

# 8080/tcp for HTTP/1.1 + HTTP/2; non-root cannot bind ports < 1024.
EXPOSE 8080
STOPSIGNAL SIGQUIT
USER 101:101
CMD ["/nginx", "-g", "daemon off;"]
################################################################################
# FINAL Nginx SSL Unprivileged
################################################################################
FROM nginx-user-unprivileged AS ssl-unprivileged

COPY --from=build-ssl /nginx /nginx

# 8443/tcp for HTTP/1.1 + HTTP/2; 8443/udp for HTTP/3 (QUIC).
EXPOSE 8443 8443/udp
################################################################################
# FINAL Nginx SSL Unprivileged Upx
################################################################################
FROM nginx-user-unprivileged AS ssl-unprivileged-upx

COPY --from=upx-ssl /nginx-upx /nginx

# 8443/tcp for HTTP/1.1 + HTTP/2; 8443/udp for HTTP/3 (QUIC).
EXPOSE 8443 8443/udp

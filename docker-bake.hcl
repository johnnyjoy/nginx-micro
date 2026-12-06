# Single source of truth for variants, tags and platforms. CI derives its
# matrices from this file (scripts/ci-matrix); local builds use ./build_all.
# No registry cache is configured here: CI sets its own cache per workflow.

variable "NGINX_VERSION" {
  default = "1.30.8"
}

# Commit and timestamp stamped into the OCI labels (CI sets these).
variable "VCS_REF" {
  default = ""
}
variable "BUILD_DATE" {
  default = ""
}

# UPX-supported platforms (based on Alpine's package availability)
variable "UPX_PLATFORMS" {
  default = [
    "linux/386",
    "linux/amd64",
    "linux/arm/v6",
    "linux/arm/v7",
    "linux/arm64",
    "linux/ppc64le"
  ]
}

# All platforms you want to build for
variable "ALL_PLATFORMS" {
  default = [
    "linux/386",
    "linux/amd64",
    "linux/arm/v6",
    "linux/arm/v7",
    "linux/arm64",
    "linux/ppc64le",
    "linux/s390x",
    "linux/riscv64"
  ]
}

group "default" {
  targets = [
    "nginx-micro",
    "nginx-micro-upx",
    "nginx-gzip",
    "nginx-gzip-upx",
    "nginx-ssi",
    "nginx-ssi-upx",
    "nginx-ssl",
    "nginx-ssl-upx",
    "nginx-ssl-unprivileged",
    "nginx-ssl-unprivileged-upx"
  ]
}

target "_common" {
  context    = "."
  dockerfile = "Dockerfile"
  args = {
    NGINX_VERSION = "${NGINX_VERSION}"
    VCS_REF       = "${VCS_REF}"
    BUILD_DATE    = "${BUILD_DATE}"
  }
}

target "nginx-micro" {
  inherits  = ["_common"]
  target    = "micro"
  platforms = "${ALL_PLATFORMS}"
  tags = [
    "tigersmile/nginx-micro:${NGINX_VERSION}",
    "tigersmile/nginx-micro:latest",
    "ghcr.io/johnnyjoy/nginx-micro:${NGINX_VERSION}",
    "ghcr.io/johnnyjoy/nginx-micro:latest"
  ]
}

target "nginx-micro-upx" {
  inherits  = ["_common"]
  target    = "micro-upx"
  platforms = "${UPX_PLATFORMS}"
  tags = [
    "tigersmile/nginx-micro:${NGINX_VERSION}-upx",
    "tigersmile/nginx-micro:upx",
    "ghcr.io/johnnyjoy/nginx-micro:${NGINX_VERSION}-upx",
    "ghcr.io/johnnyjoy/nginx-micro:upx"
  ]
}

target "nginx-gzip" {
  inherits  = ["_common"]
  target    = "gzip"
  platforms = "${ALL_PLATFORMS}"
  tags = [
    "tigersmile/nginx-micro:${NGINX_VERSION}-gzip",
    "tigersmile/nginx-micro:gzip",
    "ghcr.io/johnnyjoy/nginx-micro:${NGINX_VERSION}-gzip",
    "ghcr.io/johnnyjoy/nginx-micro:gzip"
  ]
}

target "nginx-gzip-upx" {
  inherits  = ["_common"]
  target    = "gzip-upx"
  platforms = "${UPX_PLATFORMS}"
  tags = [
    "tigersmile/nginx-micro:${NGINX_VERSION}-gzip-upx",
    "tigersmile/nginx-micro:gzip-upx",
    "ghcr.io/johnnyjoy/nginx-micro:${NGINX_VERSION}-gzip-upx",
    "ghcr.io/johnnyjoy/nginx-micro:gzip-upx"
  ]
}

target "nginx-ssi" {
  inherits  = ["_common"]
  target    = "ssi"
  platforms = "${ALL_PLATFORMS}"
  tags = [
    "tigersmile/nginx-micro:${NGINX_VERSION}-ssi",
    "tigersmile/nginx-micro:ssi",
    "ghcr.io/johnnyjoy/nginx-micro:${NGINX_VERSION}-ssi",
    "ghcr.io/johnnyjoy/nginx-micro:ssi"
  ]
}

target "nginx-ssi-upx" {
  inherits  = ["_common"]
  target    = "ssi-upx"
  platforms = "${UPX_PLATFORMS}"
  tags = [
    "tigersmile/nginx-micro:${NGINX_VERSION}-ssi-upx",
    "tigersmile/nginx-micro:ssi-upx",
    "ghcr.io/johnnyjoy/nginx-micro:${NGINX_VERSION}-ssi-upx",
    "ghcr.io/johnnyjoy/nginx-micro:ssi-upx"
  ]
}

target "nginx-ssl" {
  inherits  = ["_common"]
  target    = "ssl"
  platforms = "${ALL_PLATFORMS}"
  tags = [
    "tigersmile/nginx-micro:${NGINX_VERSION}-ssl",
    "tigersmile/nginx-micro:ssl",
    "ghcr.io/johnnyjoy/nginx-micro:${NGINX_VERSION}-ssl",
    "ghcr.io/johnnyjoy/nginx-micro:ssl"
  ]
}

target "nginx-ssl-upx" {
  inherits  = ["_common"]
  target    = "ssl-upx"
  platforms = "${UPX_PLATFORMS}"
  tags = [
    "tigersmile/nginx-micro:${NGINX_VERSION}-ssl-upx",
    "tigersmile/nginx-micro:ssl-upx",
    "ghcr.io/johnnyjoy/nginx-micro:${NGINX_VERSION}-ssl-upx",
    "ghcr.io/johnnyjoy/nginx-micro:ssl-upx"
  ]
}

target "nginx-ssl-unprivileged" {
  inherits  = ["_common"]
  target    = "ssl-unprivileged"
  platforms = "${ALL_PLATFORMS}"
  tags = [
    "tigersmile/nginx-micro:${NGINX_VERSION}-ssl-unprivileged",
    "tigersmile/nginx-micro:ssl-unprivileged",
    "ghcr.io/johnnyjoy/nginx-micro:${NGINX_VERSION}-ssl-unprivileged",
    "ghcr.io/johnnyjoy/nginx-micro:ssl-unprivileged"
  ]
}

target "nginx-ssl-unprivileged-upx" {
  inherits  = ["_common"]
  target    = "ssl-unprivileged-upx"
  platforms = "${UPX_PLATFORMS}"
  tags = [
    "tigersmile/nginx-micro:${NGINX_VERSION}-ssl-unprivileged-upx",
    "tigersmile/nginx-micro:ssl-unprivileged-upx",
    "ghcr.io/johnnyjoy/nginx-micro:${NGINX_VERSION}-ssl-unprivileged-upx",
    "ghcr.io/johnnyjoy/nginx-micro:ssl-unprivileged-upx"
  ]
}

# nginx-micro

Ultra-minimal, statically linked, multi-architecture NGINX container images—typically **hundreds of kilobytes** compressed, built `FROM scratch` with no shell and no package manager.

Designed for static sites, health checks, sidecars, and TLS-terminating front ends where image size and attack surface matter.

---

## Supported platforms

| Platform | Images | UPX (`-upx` tags) | Typical use |
| -------- | :----: | :-----------------: | ----------- |
| amd64    |   ✅   |         ✅          | Servers, cloud, laptops |
| arm64    |   ✅   |         ✅          | Apple Silicon, Pi 4/5 |
| arm/v7   |   ✅   |         ✅          | Older ARM boards, IoT |
| arm/v6   |   ✅   |         ✅          | Pi 1/Zero, legacy ARM |
| 386      |   ✅   |         ✅          | Legacy x86 |
| ppc64le  |   ✅   |         ✅          | IBM Power |
| s390x    |   ✅   |         ❌          | IBM Z |
| riscv64  |   ✅   |         ❌          | RISC-V |

UPX-compressed tags are not published for `s390x` or `riscv64` (UPX unavailable on Alpine for those platforms).

---

## Image tags

Versioned tags use the NGINX release (e.g. `1.30.8`). Images track the nginx **stable** branch (even minor versions) built against the newest OpenSSL release (currently 4.1.1). Rolling aliases are also published: `latest`, `upx`, `gzip`, `ssl`, `ssl-unprivileged`, and corresponding `-upx` names.

| Tag | gzip | SSL/TLS | SSI | UPX | Platforms | Summary |
| --- | :--: | :-----: | :-: | :-: | --------- | ------- |
| `:1.30.8` / `:latest` | ❌ | ❌ | ❌ | ❌ | all | Smallest HTTP + FastCGI |
| `:1.30.8-upx` / `:upx` | ❌ | ❌ | ❌ | ✅ | UPX platforms† | Same, smaller binary |
| `:1.30.8-gzip` / `:gzip` | ✅ | ❌ | ❌ | ❌ | all | gzip content-encoding |
| `:1.30.8-gzip-upx` / `:gzip-upx` | ✅ | ❌ | ❌ | ✅ | UPX platforms† | gzip, smaller binary |
| `:1.30.8-ssi` / `:ssi` | ✅ | ❌ | ✅ | ❌ | all | gzip + Server Side Includes |
| `:1.30.8-ssi-upx` / `:ssi-upx` | ✅ | ❌ | ✅ | ✅ | UPX platforms† | SSI, smaller binary |
| `:1.30.8-ssl` / `:ssl` | ✅ | ✅ | ❌ | ❌ | all | TLS, HTTP/2 & HTTP/3 modules, proxy, auth_request |
| `:1.30.8-ssl-upx` / `:ssl-upx` | ✅ | ✅ | ❌ | ✅ | UPX platforms† | Same, smaller binary |
| `:1.30.8-ssl-unprivileged` / `:ssl-unprivileged` | ✅ | ✅ | ❌ | ❌ | all | Rootless `-ssl` (UID 101, ports 8080/8443) |
| `:1.30.8-ssl-unprivileged-upx` / `:ssl-unprivileged-upx` | ✅ | ✅ | ❌ | ✅ | UPX platforms† | Rootless, smaller binary |

† UPX platforms: `amd64`, `arm64`, `arm/v7`, `arm/v6`, `386`, `ppc64le`.

**Every variant** includes static file serving, FastCGI (for PHP-FPM), and the realip module. The `-ssl` and `-ssl-unprivileged` tags add TLS, HTTP/2 and HTTP/3 (QUIC) modules, gzip, reverse proxy, and auth_request. SSI requires an `-ssi` tag.

**Rootless (`-ssl-unprivileged`):** the full process tree runs as UID/GID 101. Non-root processes cannot bind ports below 1024, so use **8080** (HTTP) and **8443** (HTTPS/QUIC) inside the container—map with e.g. `-p 80:8080 -p 443:8443`. Writable runtime state (`pid`, temp paths) belongs under `/tmp`. Do not use a `user` directive. See [conf-unprivileged/nginx.conf](./conf-unprivileged/nginx.conf) for the bundled layout.

---

## Size comparison

Compressed pull sizes from Docker Hub, last measured for the **1.31.8** (mainline) release; 1.30.8 sizes are expected to be similar (1 KB = 1,024 bytes):

| Platform | Official `nginx:1.31.8` | `nginx-micro:1.31.8-upx` | `nginx-micro:1.31.8` |
| -------- | :-------------------: | :----------------------: | :------------------: |
| amd64    | 60.92 MB | **469.55 KB** | 597.96 KB |
| arm64    | 59.30 MB | **447.10 KB** | 609.22 KB |
| arm/v7   | 50.72 MB | **455.12 KB** | 538.18 KB |
| arm/v6   | *N/A* | **436.58 KB** | 600.03 KB |
| 386      | 61.42 MB | **482.67 KB** | 614.01 KB |
| ppc64le  | 65.04 MB | **505.90 KB** | 666.46 KB |
| s390x    | 58.76 MB | *N/A* | 652.50 KB |
| riscv64  | *N/A* | *N/A* | 609.21 KB |

Compared to official `nginx:1.31.8`, the UPX image is **up to 136× smaller** (arm64; 133× on amd64). As a secondary baseline, `nginx:1.31.8-alpine-slim` is about 4.80–5.87 MB compressed; `nginx-micro` is roughly **9–13× smaller** than alpine-slim depending on platform.

---

## Quick start

The bundled default config includes a PHP-FPM upstream and resolves the `php-fpm` host at startup, so it needs a `php-fpm` service on the network. For **static files only**, mount a minimal config (below). Configs that run the master as root need `user nginx;`: the image has no `nobody` user. Image reference: `tigersmile/nginx-micro` on Docker Hub.

### Static HTTP

Save as `nginx-static.conf`:

```nginx
user nginx;
worker_processes 1;
error_log /dev/stderr;
pid /tmp/nginx.pid;
events { worker_connections 1024; }
http {
    access_log /dev/stdout;
    server {
        listen 80;
        root /www;
        index index.html;
        location / { try_files $uri $uri/ /index.html; }
    }
}
```

```sh
docker run --rm -p 8080:80 \
  -v "$(pwd)/nginx-static.conf:/conf/nginx.conf:ro" \
  -v "$(pwd):/www:ro" \
  tigersmile/nginx-micro:latest
```

Open [http://localhost:8080](http://localhost:8080).

### Custom config (any variant)

```sh
docker run --rm -p 8080:80 \
  -v "$(pwd)/nginx.conf:/conf/nginx.conf:ro" \
  -v "$(pwd)/site:/www:ro" \
  tigersmile/nginx-micro:latest
```

### HTTPS (`-ssl` tags)

Generate a self-signed certificate on the host, then mount config and certs. Full walkthrough: **[SSL.md](./SSL.md)**.

```sh
openssl req -x509 -newkey rsa:2048 -days 365 -nodes \
  -keyout nginx.key -out nginx.crt -subj "/CN=localhost"

docker run --rm -p 8443:443 \
  -v "$(pwd)/nginx-ssl.conf:/conf/nginx.conf:ro" \
  -v "$(pwd)/nginx.crt:/conf/nginx.crt:ro" \
  -v "$(pwd)/nginx.key:/conf/nginx.key:ro" \
  -v "$(pwd)/www:/www:ro" \
  tigersmile/nginx-micro:ssl
```

For production TLS, we still recommend a reverse proxy or cert manager for renewal and policy; the `-ssl` tags are for when you want TLS inside the container.

### Rootless HTTP (`-ssl-unprivileged`)

Use the layout from [conf-unprivileged/nginx.conf](./conf-unprivileged/nginx.conf) (HTTP on 8080). Copy or adapt it locally:

```sh
docker run --rm \
  -p 8080:8080 \
  -v "$(pwd)/conf-unprivileged/nginx.conf:/conf/nginx.conf:ro" \
  -v "$(pwd)/www:/www:ro" \
  tigersmile/nginx-micro:ssl-unprivileged
```

Add `listen 8443 ssl` and certificate paths for HTTPS on 8443 (see [SSL.md](./SSL.md)); map host 443 to 8443.

### Read-only root filesystem (any tag)

Every image keeps its pid file, lock file and temp files under `/tmp`, so a tmpfs there is all a read-only root needs. Mode `1777` lets both root-started and UID 101 processes write to it. CI runs every tag this way.

```sh
docker run --rm \
  --read-only \
  --tmpfs /tmp:rw,mode=1777 \
  -p 8080:8080 \
  -v "$(pwd)/conf-unprivileged/nginx.conf:/conf/nginx.conf:ro" \
  -v "$(pwd)/www:/www:ro" \
  tigersmile/nginx-micro:ssl-unprivileged
```

### PHP-FPM (Compose)

The default bundled config expects a `php-fpm` service on the Docker network:

```yaml
services:
  nginx:
    image: tigersmile/nginx-micro:latest
    ports:
      - "8080:80"
    volumes:
      - ./conf:/conf
      - ./www:/www
    depends_on:
      - php-fpm
    networks: [web]
  php-fpm:
    image: php:fpm
    volumes:
      - ./www:/www
    networks: [web]
networks:
  web:
```

### Rootless + read-only (Compose)

```yaml
services:
  nginx:
    image: tigersmile/nginx-micro:ssl-unprivileged
    read_only: true
    tmpfs:
      - /tmp:rw,mode=1777
    ports:
      - "8080:8080"
    volumes:
      - ./conf-unprivileged/nginx.conf:/conf/nginx.conf:ro
      - ./www:/www:ro
```

---

## Verification

After building or pulling images, run runtime checks locally:

```sh
./scripts/verify-images              # all variants (auto-detects local or Hub tags)
./scripts/verify-images --variant ssl
./scripts/verify-images --help
```

CI builds every variant on all eight platforms and runs `verify-images` against each one on its own platform (natively or under QEMU). Checks include config syntax, process start, HTTP/HTTPS responses, gzip, SSI, reverse proxy with upstream keepalive, the UID 101 user, and, for every tag, the bundled config on a read-only rootfs (`/healthz`, no version in the `Server` header, dotfiles and unknown `.php` paths return 404). On `-ssl` tags it also boots the [SSL.md](./SSL.md) example and checks HTTP/2, the HTTP/3 `Alt-Svc` header and that TLS 1.1 is refused.

Releases verify the exact digests they pushed before any tag is published.

Not covered by automated tests: an HTTP/3 (QUIC) request end to end, and FastCGI with a live php-fpm.

---

## Default bundled `nginx.conf`

Privileged tags ship [conf/nginx.conf](./conf/nginx.conf): the master starts as root (container default) and workers run as `nginx` (UID 101). Unprivileged tags ship [conf-unprivileged/nginx.conf](./conf-unprivileged/nginx.conf), which runs everything as UID 101 on port 8080. Both:

- keep the pid and temp files in `/tmp`
- log access to stdout and errors to stderr
- turn off `server_tokens`, use short client timeouts, and allow 1 MB request bodies
- answer `GET /healthz` with `ok` (no access log entry), for liveness/readiness probes
- return 404 for dotfiles such as `/.git` or `/.env` (ACME `/.well-known/` is allowed)
- pass only existing `.php` scripts to `php-fpm:9000`
- run one worker (`worker_processes 1`); raise it for TLS-heavy traffic
- give in-flight requests up to 10 s to finish on `docker stop` (SIGQUIT); keep Docker's `--stop-timeout` / Kubernetes' `terminationGracePeriodSeconds` above that

Mount your own file at `/conf/nginx.conf` to replace it entirely.

---

## Design notes

| Topic | Detail |
| ----- | ------ |
| Base image | `FROM scratch` — no shell, no package manager |
| Source | GPG-verified nginx (and OpenSSL on `-ssl` builds) at build time |
| Logs | Access and error logs to stdout/stderr |
| HTTP only by default | Well suited behind Traefik, Caddy, cloud load balancers, etc. |
| `-ssl` tags | TLS termination inside the container when you mount certs and config |
| autoindex | Not included |
| Multi-arch | Built via `docker-bake.hcl`; runtime-verified on every platform |

---

## Security

- **Standard tags:** nginx master runs as root so it can bind 80/443; workers drop to UID 101 (`user nginx` in config). This is normal nginx behavior inside the container.
- **`-ssl-unprivileged` tags:** entire tree runs as UID 101; use high ports and `/tmp` for writable paths.
- **Reduced attack surface:** no shell or interpreter in the image; static binary only. Mount read-only configs and content where possible.

### Kubernetes Pod Security Standards

| Tags | `baseline` | `restricted` |
| ---- | :--------: | :----------: |
| `-ssl-unprivileged`, `-ssl-unprivileged-upx` | ✅ | ✅ (`runAsNonRoot`, drop `ALL`, read-only rootfs with an `emptyDir` on `/tmp`) |
| all other tags | ✅ | ❌ (the master starts as root and needs `NET_BIND_SERVICE`, `SETUID`, `SETGID`) |

### UPX trade-offs

The `-upx` tags trade a little runtime cost for size:

- Each nginx process unpacks its own copy of the binary in memory, so pages are not shared between the master and workers (roughly the binary size, 1.3–6.6 MB, per process).
- The unpacker needs memory that is written and then executed. SELinux `execmem` denials or hardened runtimes that enforce W^X can block it.
- Some antivirus and image scanners flag packed binaries, or cannot identify the nginx version inside them.

If any of these matter, use the plain tags; they are the same build without compression.

### Verifying images

Starting with the first release after 1.31.8, every published image is signed with [cosign](https://github.com/sigstore/cosign) (keyless, through GitHub Actions OIDC) and carries a GitHub build-provenance attestation tying it to this repository and commit:

```sh
cosign verify tigersmile/nginx-micro:1.30.8 \
  --certificate-identity-regexp '^https://github.com/johnnyjoy/nginx-micro/\.github/workflows/release\.yml@refs/tags/v' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com

gh attestation verify oci://ghcr.io/johnnyjoy/nginx-micro:1.30.8 --repo johnnyjoy/nginx-micro
```

The source tarballs themselves are SHA-256 pinned and GPG-verified against the keys in [keys/](./keys/README.md) during the build.

---

## Build locally

```sh
./build_all                          # all variants for this machine's platform, tagged nginx-micro:*
./build_all nginx-ssl                # just one bake target
docker buildx bake                 # multi-arch per docker-bake.hcl
./scripts/verify-images              # after images exist
```

Requires Docker Buildx; QEMU for cross-platform builds.

---

## License

[MIT License](./LICENSE). © 2025 James Dornan.

---

## Community

Issues and pull requests are welcome on [GitHub](https://github.com/johnnyjoy/nginx-micro). If nginx-micro helps your project, a star is appreciated.

---

## Why not the official nginx image?

- **Up to 136× smaller** than official `nginx:1.31.8` (UPX variant, platform-dependent).
- Minimal runtime: no distribution packages, no shell.
- A good fit for CI, health checks, microservices, and edge deployments where every megabyte counts.

*Project by [johnnyjoy](https://github.com/johnnyjoy).*

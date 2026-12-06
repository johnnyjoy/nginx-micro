# 🚀 Quick SSL/TLS Testing with nginx-micro

**Test HTTPS with your ultra-minimal nginx-micro image on any platform in seconds.
No need for shell access in the container—everything is mounted at runtime.**

---

## 1. Generate a Self-Signed SSL Certificate

Run **on your host** (Linux/Mac/WSL/PowerShell), not inside the container:

```sh
openssl req -x509 -newkey rsa:2048 -days 365 -nodes \
  -keyout nginx.key -out nginx.crt \
  -subj "/CN=localhost"
```

This creates two files:

* `nginx.key` (private key)
* `nginx.crt` (certificate)

---

## 2. A hardened SSL nginx.conf

Create a file named `nginx.conf` with the following. It enables TLS 1.2/1.3 only, HTTP/2 and HTTP/3 (QUIC). CI boots this exact config on every `-ssl` tag (`tests/verify/conf/ssl-example.conf`).

```nginx
user  nginx;
worker_processes  auto;
error_log  /dev/stderr;
pid        /tmp/nginx.pid;

events { worker_connections  1024; }

http {
    include       mime.types;
    default_type  application/octet-stream;
    access_log    /dev/stdout;
    server_tokens off;

    server {
        listen 443 ssl;
        listen 443 quic reuseport;
        http2  on;
        server_name _;

        ssl_certificate     /conf/nginx.crt;
        ssl_certificate_key /conf/nginx.key;

        ssl_protocols       TLSv1.2 TLSv1.3;
        ssl_session_cache   shared:SSL:1m;
        ssl_session_timeout 1d;
        ssl_session_tickets off;

        # Tell browsers HTTP/3 is available (use the port clients connect to).
        add_header Alt-Svc 'h3=":443"; ma=86400' always;
        # With a real certificate, also enable HSTS:
        # add_header Strict-Transport-Security "max-age=63072000" always;

        root  /www;
        index index.html;

        location / {
            try_files $uri $uri/ =404;
        }
    }
}
```

For the `-ssl-unprivileged` tags, remove the `user` line and change both `listen 443` lines (and the `Alt-Svc` port) to `8443`: a non-root process cannot switch users or bind ports below 1024.

---

## 3. Run nginx-micro with SSL

Make sure you have at least one file in your `./www` directory (e.g., `index.html`).

```sh
docker run --rm -p 8443:443 -p 8443:443/udp \
  -v $(pwd)/nginx.conf:/conf/nginx.conf:ro \
  -v $(pwd)/nginx.crt:/conf/nginx.crt:ro \
  -v $(pwd)/nginx.key:/conf/nginx.key:ro \
  -v $(pwd)/www:/www:ro \
  tigersmile/nginx-micro:1.30.8-ssl-upx
```

* The container listens on 443/tcp and 443/udp (HTTP/3), published as 8443 on your host. To test HTTP/3 through a different host port, set the `Alt-Svc` port to the host port.
* All configs and certs are mounted read-only

---

## 4. Test the HTTPS Endpoint

### In your browser:

* Go to: [https://localhost:8443](https://localhost:8443)
* You’ll see a certificate warning (expected for self-signed). Accept/ignore to proceed.

### With `curl`:

```sh
curl -k https://localhost:8443
```

> `-k` skips certificate validation (perfect for dev/test use).

---

## 5. Troubleshooting

* **`open() "/tmp/nginx.pid" failed` or `/tmp/client_body` errors?**
  Every image keeps its pid file and temp files under `/tmp`. With `--read-only`, add `--tmpfs /tmp`. If you mount your own volume on `/tmp`, it must be writable by the nginx user (uid 101).

* **"user" directive warning?**
  Ignore unless you’re running as root.
  If running as a non-root user, the directive is ignored.

---

## 6. Notes

* **Never use self-signed certs in production!**
  For real deployments, use certificates from a trusted CA (Let’s Encrypt, etc).

* **For HTTP/2/3:**
  See [nginx.org docs](https://nginx.org/en/docs/http/ngx_http_v2_module.html) and [QUIC/HTTP3](https://quic.nginx.org/readme.html).

---

## 7. Example: FastCGI (PHP-FPM) behind SSL

Add this to your `nginx.conf` inside the `server { ... }` block:

```nginx
location ~ \.php$ {
    fastcgi_pass   php-fpm:9000;
    fastcgi_index  index.php;
    include        fastcgi_params;
}
```

Run a `php-fpm` container in the same Docker network, and mount your site to `/www`.

---

**Ultra-minimal, blazing-fast SSL with nginx-micro—everywhere.**

---

If you hit any issues, open a GitHub issue with your error and config.
Happy hacking!

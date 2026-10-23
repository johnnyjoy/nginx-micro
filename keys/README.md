# Vendored release-signing public keys (nginx + OpenSSL)

These are the OpenPGP public keys used to sign the nginx and OpenSSL release
tarballs (`*.tar.gz.asc`). They are **vendored here on purpose**: the Docker
build imports *only* these reviewed keys and refuses any tarball whose signature
is not made by one of the pinned fingerprints below.

This avoids the weaker pattern of fetching keys from the artifact's own origin
at build time and verifying a tarball from that same origin against them — which
gives an attacker who controls that origin the ability to supply both a
malicious tarball and a matching key.

## Pinned primary fingerprints

### nginx — `NGINX_GPG_FINGERPRINTS` (any of these is accepted)

| File                | Owner                                     | Primary key fingerprint                    | Expires    |
| ------------------- | ----------------------------------------- | ------------------------------------------ | ---------- |
| `arut.key`          | Roman Arutyunyan                          | `43387825DDB1BB97EC36BA5D007C8D7C15D87369` | never      |
| `nginx_signing.key` | nginx signing key <signing-key@nginx.com> | `8540A6F18833A80E9C1653A42FD21310B49F6B46` | never      |
| `pluknet.key`       | Sergey Kandaurov                          | `D6786CE303D9A9022998DC6CC8464D549AF75C0A` | never      |
| `thresh.key`        | Konstantin Pavlov                         | `13C82A63B603576156E30A4EA0EA981B66B0D967` | 2027-05-17 |

`sb.key` (Sergey Budnevitch, `7338973069ED3F443F4D37DFA64FD5B17ADB39A8`) expired
on 2016-08-10. It is kept for history only and is **not** accepted by the build.

### OpenSSL — `OPENSSL_GPG_FINGERPRINT`

| File          | Owner                            | Primary key fingerprint                    | Expires    |
| ------------- | -------------------------------- | ------------------------------------------ | ---------- |
| `openssl.key` | OpenSSL <openssl@openssl.org>    | `B146647E45A7B33947AB226B2A2C87D161692D40` | 2031-05-26 |
| `openssl-legacy.key` | OpenSSL (retired; releases ≤ 4.0.2) | `BA5473A2B0587B07FB27CF2D216094DFD0CB81EF` | expired 2026-06-14 |

Expiry dates are read from the vendored files (`gpg --show-keys`). A key that
expires must be refreshed from the sources below and re-checked against a
second source (nginx.org over HTTPS and keys.openpgp.org, or OpenSSL's
`doc/fingerprints.txt`) before the build will trust a newer signature.

## How these were obtained

nginx keys — downloaded from the keys linked on <https://nginx.org/en/pgp_keys.html>:

```sh
for k in arut nginx_signing pluknet sb thresh; do
  wget -O "keys/${k}.key" "https://nginx.org/keys/${k}.key"
done
```

OpenSSL key — the current signing certificate. Releases from 4.0.3 (Sep 2026)
on are signed by its subkey `C46ED3F2CBEFDA1FDAADA44264ED7B1DCCE71CB2`. The
primary fingerprint matches <https://openssl-library.org/source/> and
`doc/fingerprints.txt` in the OpenSSL repo. Fetched by fingerprint:

```sh
wget -O keys/openssl.key \
  "https://keys.openpgp.org/vks/v1/by-fingerprint/B146647E45A7B33947AB226B2A2C87D161692D40"
```

`openssl-legacy.key` (`BA5473A2…D0CB81EF`) is the retired key that signed
earlier releases. It is kept only for verifying old tarballs and is not
imported by the build.

## Verifying / refreshing

Re-derive the fingerprints from the vendored files and compare against the
table above before trusting any change to this directory:

```sh
export GNUPGHOME="$(mktemp -d)"
for f in keys/*.key; do
  echo "--- $f ---"
  gpg --quiet --with-colons --import-options show-only --import "$f" \
    | awk -F: '/^fpr:/ { print $10; exit }'
done
```

When the nginx team rotates or adds a signer, add the new `.key` file here and
add its primary fingerprint to `NGINX_GPG_FINGERPRINTS` in the `Dockerfile`.
Treat any unexpected fingerprint change as a security event.

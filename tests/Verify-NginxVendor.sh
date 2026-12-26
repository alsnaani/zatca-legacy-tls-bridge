#!/usr/bin/env bash
# Release-time verification, not executed on customer servers.
set -euo pipefail
umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GNUPGHOME="$work/gnupg"
mkdir -m 700 "$GNUPGHOME"
cd "$work"
download() { curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --connect-timeout 20 --max-time 120 --retry 2 "$1" -o "$2"; }
archive=nginx-1.31.11.zip
download "https://nginx.org/download/$archive" "$archive"
printf '%s  %s\n' '1913c83d49159b2624106da6337095d34d835056ce585b91dd3aa76178f16538' "$archive" | sha256sum --check
download "https://nginx.org/download/$archive.asc" "$archive.asc"
# The exact official author/signing keys listed on nginx.org/en/pgp_keys.html.
# No keyservers, trust override, or dynamically discovered signing key URLs.
for key in arut pluknet sb thresh sai nginx_signing; do
  download "https://nginx.org/keys/$key.key" "$key.key"
  gpg --batch --import "$key.key"
done
gpg --batch --no-auto-key-retrieve --verify "$archive.asc" "$archive"
echo 'PASS: pinned Nginx archive and detached vendor PGP signature verified.'

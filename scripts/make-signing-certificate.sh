#!/bin/bash
# Creates the self-signed code signing certificate for release builds. Run it once, ever:
#
#   scripts/make-signing-certificate.sh <new directory outside any git work tree>
#
# It writes ap-signing.p12 (certificate + private key) and ap-signing.password, and prints the commands that store
# them as GitHub Actions secrets. It touches no keychain and uploads nothing.
# Keep both files somewhere safe (a password manager): macOS ties each user's permission grant to this certificate, so
# losing or replacing it forces every user to grant again.
set -euo pipefail

[ $# -eq 1 ] || { echo "usage: $0 <new directory outside any git work tree>" >&2; exit 2; }
umask 077
# mkdir without -p: fails when the directory exists, so an earlier certificate is never overwritten
mkdir "$1"
OUT="$(cd "$1" && pwd -P)"
# Any work tree, not just this checkout: the main one, a linked worktree or another repository could commit the key too
if [ "$(git -C "$OUT" rev-parse --is-inside-work-tree 2>/dev/null)" = "true" ]; then
  rmdir "$OUT"
  echo "error: $OUT is inside a git work tree" >&2
  exit 1
fi
trap 'rm -f "$OUT/key.pem" "$OUT/cert.pem" "$OUT/openssl.cnf"' EXIT

cat > "$OUT/openssl.cnf" <<'CONFIG'
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = Ap Release Signing
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
subjectKeyIdentifier = hash
CONFIG

# macOS's own LibreSSL, not a Homebrew OpenSSL 3, whose default .p12 encryption `security import` can't read.
# 7300 days = 20 years
OPENSSL=/usr/bin/openssl
"$OPENSSL" rand -hex 32 | tr -d '\n' > "$OUT/ap-signing.password"
"$OPENSSL" req -x509 -newkey rsa:2048 -sha256 -nodes -days 7300 \
  -config "$OUT/openssl.cnf" -keyout "$OUT/key.pem" -out "$OUT/cert.pem"
"$OPENSSL" pkcs12 -export -name "Ap Release Signing" -inkey "$OUT/key.pem" -in "$OUT/cert.pem" \
  -passout "file:$OUT/ap-signing.password" -out "$OUT/ap-signing.p12"

"$OPENSSL" x509 -in "$OUT/cert.pem" -noout -fingerprint -sha1 -enddate
cat <<DONE

Wrote $OUT/ap-signing.p12 and $OUT/ap-signing.password
Back both up, then store them as repository secrets:

  base64 -i "$OUT/ap-signing.p12" | gh secret set AP_SIGNING_CERTIFICATE_P12 --repo sadayuki-matsuno/ap
  gh secret set AP_SIGNING_CERTIFICATE_PASSWORD --repo sadayuki-matsuno/ap < "$OUT/ap-signing.password"
DONE

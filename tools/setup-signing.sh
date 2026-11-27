#!/bin/zsh
# One-time setup: creates a self-signed code-signing certificate called
# "Graft & Craft Local" in your login keychain.
#
# Why: macOS ties the Accessibility grant to the app's signature. Ad-hoc
# signatures change on every rebuild, so the grant goes stale and the app asks
# again. Signing with this fixed certificate keeps the signature's identity the
# same across rebuilds, so you grant Accessibility once.
#
# The certificate is only used by ./gc build. To remove it:
#   security delete-identity -c "Graft & Craft Local"
set -euo pipefail

NAME="Graft & Craft Local"
KEYCHAIN=~/Library/Keychains/login.keychain-db

if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "Certificate \"$NAME\" already exists; nothing to do."
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"

# macOS's own LibreSSL writes a .p12 that `security import` accepts;
# Homebrew's OpenSSL 3+ defaults to algorithms it rejects.
OPENSSL=/usr/bin/openssl

"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -subj "/CN=$NAME" \
  -addext "basicConstraints=critical,CA:false" \
  -addext "keyUsage=critical,digitalSignature" \
  -addext "extendedKeyUsage=critical,codeSigning" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null

# Throwaway password for the .p12 hand-off only; never printed, deleted with $WORK.
P12_PASS="$("$OPENSSL" rand -hex 16)"
"$OPENSSL" pkcs12 -export -name "$NAME" \
  -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -out "$WORK/identity.p12" -passout "pass:$P12_PASS"

# -T lets codesign use the private key without a keychain prompt each build.
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$P12_PASS" -T /usr/bin/codesign

echo "Created \"$NAME\" in your login keychain."

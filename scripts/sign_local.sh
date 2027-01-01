#!/bin/bash
# Signs a local build of Doca with a certificate that exists only on this Mac.
#
#   scripts/sign_local.sh <path/to/Doca.app>
#
# macOS ties permissions such as Accessibility to an app's signature. An
# unsigned build gets a new identity every time, so macOS would ask for every
# permission again after each build. Signing with the same local certificate
# keeps them.
#
# The certificate lives in its own keychain. Its password is random and kept in
# your login keychain. To undo everything:
#
#   security delete-keychain doca-signing.keychain-db
#   security delete-generic-password -s doca-signing-keychain
set -euo pipefail

APP="${1:?usage: scripts/sign_local.sh <path/to/Doca.app>}"
NAME="Doca Local Signing"
KEYCHAIN="$HOME/Library/Keychains/doca-signing.keychain-db"
SERVICE="doca-signing-keychain"

WORK="$(mktemp -d)"
CREATING=""
SEARCH_LIST=()
cleanup() {
  rm -rf "$WORK"
  # A half-made keychain would make every later run fail.
  if [ -n "$CREATING" ]; then security delete-keychain "$KEYCHAIN" 2>/dev/null || true; fi
  if [ "${#SEARCH_LIST[@]}" -gt 0 ]; then security list-keychains -d user -s "${SEARCH_LIST[@]}"; fi
}
trap cleanup EXIT

create_identity() {
  local work="$WORK" password
  password="$(openssl rand -hex 24)"

  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$work/key.pem" -out "$work/cert.pem" -subj "/CN=$NAME" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" 2>"$work/openssl.log" \
    || { cat "$work/openssl.log" >&2; return 1; }
  /usr/bin/openssl pkcs12 -export -inkey "$work/key.pem" -in "$work/cert.pem" \
    -out "$work/identity.p12" -passout "pass:$password"

  CREATING=1
  security create-keychain -p "$password" "$KEYCHAIN"
  security add-generic-password -U -a "$USER" -s "$SERVICE" -w "$password"
  security unlock-keychain -p "$password" "$KEYCHAIN"
  security import "$work/identity.p12" -k "$KEYCHAIN" -P "$password" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$KEYCHAIN" >/dev/null
  CREATING=""
  echo "Created the local certificate \"$NAME\"."
}

[ -f "$KEYCHAIN" ] || create_identity
security unlock-keychain -p "$(security find-generic-password -s "$SERVICE" -w)" "$KEYCHAIN"

# codesign only finds identities in keychains on the search list, so ours joins
# the list while signing and leaves it again on exit.
while IFS= read -r line; do SEARCH_LIST+=("$line"); done \
  < <(security list-keychains -d user | sed -E 's/^ *"(.*)"$/\1/' | grep -vF "$KEYCHAIN")
security list-keychains -d user -s "${SEARCH_LIST[@]}" "$KEYCHAIN"

HASH="$(security find-certificate -c "$NAME" -Z "$KEYCHAIN" | awk '/SHA-1/ {print $NF}')"
sign() { codesign --force --timestamp=none --keychain "$KEYCHAIN" --sign "$HASH" "$@"; }

# Inside out: nested code must be signed before what contains it.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
for item in "$SPARKLE"/XPCServices/*.xpc "$SPARKLE/Autoupdate" "$SPARKLE/Updater.app" \
            "$APP"/Contents/Frameworks/*.framework \
            "$APP"/Contents/Library/LoginItems/*.app \
            "$APP"/Contents/MacOS/*.dylib; do
  [ -e "$item" ] && sign "$item"
done
sign "$APP"
codesign --verify --deep --strict "$APP"
codesign -d -r- "$APP" 2>&1 | grep designated

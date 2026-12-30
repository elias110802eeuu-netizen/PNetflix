#!/bin/bash
# Signs an APK with the owner's key, creating the key the first time.
#
#   scripts/sign_android.sh <app-release.apk> <PNetflix.apk> <key folder>
#
# The folder must be kept: Android only updates an app with the same key.
set -euo pipefail
in="$1" out="$2" keys="$3"
sdk="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}"
tools=$(ls -d "$sdk"/build-tools/* | sort -V | tail -1)
export JAVA_HOME="${JAVA_HOME:-/opt/homebrew/opt/openjdk@17}"
export PATH="$JAVA_HOME/bin:$PATH"

mkdir -p "$keys"
chmod 700 "$keys"
if [ ! -f "$keys/pnetflix.keystore" ]; then
  (umask 077; openssl rand -hex 24 > "$keys/clave.txt")
  keytool -genkeypair -keystore "$keys/pnetflix.keystore" -storetype PKCS12 \
    -storepass:file "$keys/clave.txt" -alias pnetflix -keyalg RSA -keysize 4096 \
    -validity 12000 -dname "CN=PNetflix" 2>/dev/null
  chmod 600 "$keys/pnetflix.keystore"
fi

aligned=$(mktemp)
trap 'rm -f "$aligned"' EXIT
"$tools/zipalign" -f -p 4 "$in" "$aligned"
"$tools/apksigner" sign --ks "$keys/pnetflix.keystore" --ks-key-alias pnetflix \
  --ks-pass "file:$keys/clave.txt" --out "$out" "$aligned"
rm -f "$out.idsig"
"$tools/apksigner" verify --print-certs "$out" | head -2

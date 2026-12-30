#!/bin/bash
# Firma PNetflix con tu Apple ID y la instala en el iPhone conectado por cable.
# Se abre con doble clic. Sirve también para renovarla: no borra tus datos.
set -euo pipefail
cd "$(dirname "$0")"

say() { printf '\n\033[1m%s\033[0m\n' "$*"; }
stop() {
  say "✗ $1"
  shift
  printf '  %s\n' "$@"
  exit 1
}
trap '[ $? -eq 0 ] || say "No se ha instalado. Arregla lo de arriba y vuelve a abrir este archivo."' EXIT

# ── Qué se instala ──
ipa="${1:-}"
for place in . .. ../entrega ../../entrega "$HOME/Downloads"; do
  [ -n "$ipa" ] || [ ! -f "$place/PNetflix-iOS.ipa" ] || ipa="$place/PNetflix-iOS.ipa"
done
[ -f "$ipa" ] || stop "No encuentro PNetflix-iOS.ipa." \
  "Descárgalo de la página de descargas y déjalo junto a este archivo."

# ── Xcode y tu cuenta ──
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
[ -d "$DEVELOPER_DIR" ] || stop "Falta Xcode." "Instálalo gratis desde la App Store."
team="${EQUIPO:-}"
for key in IDEProvisioningTeamByIdentifier IDEProvisioningTeams; do
  [ -n "$team" ] || team=$(defaults read com.apple.dt.Xcode "$key" 2>/dev/null |
    sed -nE 's/.*teamID = "?([A-Z0-9]{10})"?;.*/\1/p' | head -1 || true)
done
[ -n "$team" ] || stop "Xcode no tiene tu Apple ID." \
  "Abre Xcode → Ajustes → Cuentas (Accounts) → + → Apple ID, e inicia sesión." \
  "Es gratis y solo se hace una vez."

# ── El iPhone ──
work=$(mktemp -d)
trap 'code=$?; rm -rf "$work"; [ $code -eq 0 ] || say "No se ha instalado. Arregla lo de arriba y vuelve a abrir este archivo."' EXIT
say "Buscando tu iPhone…"
xcrun devicectl list devices --json-output "$work/devices.json" >/dev/null 2>&1 || true
phone=$(/usr/bin/python3 -I - "$work/devices.json" <<'PY' || true
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    h = d.get("hardwareProperties", {})
    c = d.get("connectionProperties", {})
    if (h.get("platform") == "iOS" and h.get("reality") == "physical"
            and c.get("pairingState") == "paired"
            and c.get("tunnelState") != "unavailable"):
        print(h["udid"], d["deviceProperties"]["name"], sep="\t")
        break
PY
)
[ -n "$phone" ] || stop "No veo ningún iPhone." \
  "Conéctalo por cable, desbloquéalo y pulsa «Confiar en este ordenador»."
udid=${phone%%$'\t'*}
say "✓ ${phone#*$'\t'}"

# ── El permiso de Apple ──
# Un identificador por cuenta: Apple no deja que dos usen el mismo.
bundle="com.pnetflix.app.$(tr '[:upper:]' '[:lower:]' <<<"$team")"
say "Pidiendo a Apple el permiso para este iPhone…"
if ! xcodebuild -project firma/Firma.xcodeproj -scheme Firma -configuration Debug \
  -destination "id=$udid" -derivedDataPath "$work/build" \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
  DEVELOPMENT_TEAM="$team" PRODUCT_BUNDLE_IDENTIFIER="$bundle" \
  build >"$work/log.txt" 2>&1; then
  grep -E "error:" "$work/log.txt" | sort -u | head -5 || true
  stop "Apple no ha dado el permiso." \
    "Si habla de «Developer Mode»: en el iPhone, Ajustes → Privacidad y seguridad" \
    "→ Modo de desarrollador, actívalo y deja que se reinicie."
fi
permit="$work/build/Build/Products/Debug-iphoneos/Firma.app"

# ── Firmar e instalar ──
say "Firmando PNetflix…"
unzip -q "$ipa" -d "$work/app"
app=$(echo "$work"/app/Payload/*.app)
cp "$permit/embedded.mobileprovision" "$app/"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $bundle" "$app/Info.plist"
codesign -d --entitlements - --xml "$permit" >"$work/rights.plist" 2>/dev/null
identity=$(codesign -dvv "$permit" 2>&1 | sed -n 's/^Authority=//p' | head -1)
find "$app/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -print0 |
  xargs -0 -P 4 -n 1 codesign --force --sign "$identity" >/dev/null 2>&1
codesign --force --sign "$identity" --entitlements "$work/rights.plist" "$app" 2>/dev/null
codesign --verify --deep --strict "$app"

say "Instalando en el iPhone…"
xcrun devicectl device install app --device "$udid" "$app" >"$work/log.txt" 2>&1 || {
  grep -iE "error|reason" "$work/log.txt" | head -5 || true
  stop "El iPhone no ha aceptado la app." "Comprueba que está desbloqueado y con sitio libre."
}

until=$(security cms -D -i "$app/embedded.mobileprovision" 2>/dev/null |
  plutil -extract ExpirationDate raw - 2>/dev/null | cut -c1-10 || true)
say "✓ PNetflix está en tu iPhone."
echo "  La primera vez: Ajustes → General → VPN y gestión de dispositivos →"
echo "  tu Apple ID → Confiar. Después, ábrela."
[ -z "$until" ] || echo "  Funciona hasta el $until. Para renovarla, abre otra vez este archivo."

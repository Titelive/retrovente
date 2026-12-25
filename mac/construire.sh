#!/bin/sh
# Fabrique RetroRevente.app (Mac Apple Silicon et Intel, macOS 12 ou plus) sans projet Xcode :
# il suffit des outils en ligne de commande d'Apple (xcode-select --install). GitHub le fait tout seul (.github/workflows/mac.yml).
#   sh mac/construire.sh            → mac/build/RetroRevente.app et mac/build/RetroRevente-mac.zip
# L'extension est embarquée telle quelle (commun.js, lbc.js, ebay.js, appli.js, popup) : une modification de l'extension
# est reprise au prochain build de l'app.
set -eu
cd "$(dirname "$0")/.."
SORTIE=${SORTIE:-mac/build}   # dossier de sortie (publier-mise-a-jour.sh en prend un hors iCloud Drive)
APP="$SORTIE/RetroRevente.app"
VERSION=$(tr -d ' \n' < mac/VERSION)
BUILD=${BUILD:-1}
rm -rf "$SORTIE"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/extension"

echo "Compilation (Apple Silicon et Intel)…"
for a in arm64 x86_64; do
  xcrun swiftc -O -target "$a-apple-macos13.0" -module-name RetroRevente \
    -o "$SORTIE/RetroRevente-$a" mac/Sources/*.swift \
    -framework AppKit -framework WebKit -framework UserNotifications -framework SwiftUI -framework PhotosUI -framework Photos
done
lipo -create -output "$APP/Contents/MacOS/RetroRevente" "$SORTIE/RetroRevente-arm64" "$SORTIE/RetroRevente-x86_64"
rm "$SORTIE/RetroRevente-arm64" "$SORTIE/RetroRevente-x86_64"

sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD/" mac/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

# Extension embarquée (mêmes fichiers que pour Safari, Chrome, Firefox) et pont vers l'app.
cp extension/manifest.json extension/commun.js extension/lbc.js extension/ebay.js extension/stats.js extension/stats-page.js extension/appli.js extension/popup.html extension/popup.js "$APP/Contents/Resources/extension/"
cp -R extension/img extension/icones extension/polices "$APP/Contents/Resources/extension/"
cp mac/pont.js mac/cookies.js mac/bloqueur.json server/partie-lot.js "$APP/Contents/Resources/"

# Icône de l'app : jeu d'images macOS prêt (marges macOS 26). Toutes les tailles sont réduites depuis l'image 1024 : une petite taille d'une autre forme fait enfermer l'icône par macOS dans un cadre gris. Pas de 16 ni de 32 px (macOS les réduit lui-même depuis les grandes) : elles suffisaient à faire apparaître ce cadre.
SET="$SORTIE/AppIcon.iconset"; rm -rf "$SET"; cp -R mac/AppIcon.iconset "$SET"
iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$SET"

# Signature : « Developer ID » quand SIGNATURE donne l'identité (GitHub, avec le certificat de Titelive), avec le
# « runtime renforcé » et l'horodatage demandés par la notarisation d'Apple ; sinon « ad hoc » (sans compte Apple),
# le minimum pour lancer l'app sur Apple Silicon.
# Droits (mac/RetroRevente.entitlements) : l'accès à Photos, refusé sinon par le runtime renforcé.
if [ -n "${SIGNATURE:-}" ]; then
  case "$SIGNATURE" in "Developer ID Application:"*) ;; *) echo "❌ SIGNATURE doit être une identité « Developer ID Application » (reçu : $SIGNATURE)." >&2; exit 1 ;; esac
  codesign --force --options runtime --timestamp --entitlements mac/RetroRevente.entitlements --sign "$SIGNATURE" "$APP"
else
  codesign --force --deep --sign - "$APP"
fi
codesign --verify --deep --strict "$APP"
if [ -n "${SIGNATURE:-}" ]; then codesign -dv "$APP" 2>&1 | grep -E "^(Authority=Developer ID Application|TeamIdentifier=)"; fi

ditto -c -k --keepParent "$APP" "$SORTIE/RetroRevente-mac.zip"
echo "Prêt : $APP (version $VERSION, build $BUILD) et $SORTIE/RetroRevente-mac.zip"

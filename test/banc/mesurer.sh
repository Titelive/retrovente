#!/bin/bash
# Mesure la fluidité d'une copie des sources de l'app Mac : bash test/banc/mesurer.sh <dossier du dépôt à mesurer> <résultat.json> [nombre d'articles]
# La fenêtre est toujours de la même taille (LARGEUR, HAUTEUR), sinon celle de l'essai d'avant revient et fausse la comparaison.
# RR_BANC_PROFIL=rubriques ou fiches : ce seul geste en boucle pendant 20 s, à relever avec « sample RetroRevente 15 ».
# Copie d'essai à part (identifiant, dossier personnel et données factices) : la vraie app et ses réglages ne sont jamais touchés.
set -euo pipefail
ICI="$(cd "$(dirname "$0")" && pwd)"; DEPOT="$(cd "$1" && pwd)"; SORTIE="$2"; NB="${3:-60}"
T="$(mktemp -d /tmp/rr-banc.XXXXXX)"; trap 'rm -rf "$T"' EXIT
mkdir -p "$T/src" "$T/maison" "$T/Banc.app/Contents/MacOS" "$T/Banc.app/Contents/Resources/extension"
cp "$DEPOT"/mac/Sources/*.swift "$ICI/Banc.swift" "$T/src/"
# Le banc démarre juste avant l'app.
sed -i '' 's/^app\.run()$/MainActor.assumeIsolated { Banc.preparer() }; app.run()/' "$T/src/main.swift"
xcrun swiftc -O -j 8 -target arm64-apple-macos14.0 -module-name RetroRevente -o "$T/Banc.app/Contents/MacOS/RetroRevente" "$T"/src/*.swift \
  -framework AppKit -framework WebKit -framework UserNotifications -framework SwiftUI -framework PhotosUI -framework Photos
sed -e "s/__VERSION__/0.0.1/" -e "s/__BUILD__/1/" "$DEPOT/mac/Info.plist" > "$T/Banc.app/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string fr.retrorevente.essai-fluide "$T/Banc.app/Contents/Info.plist"
cp "$DEPOT"/extension/*.js "$DEPOT"/extension/*.json "$DEPOT"/extension/*.html "$T/Banc.app/Contents/Resources/extension/" 2>/dev/null || true
cp "$DEPOT"/mac/pont.js "$DEPOT"/mac/cookies.js "$DEPOT"/mac/bloqueur.json "$DEPOT"/server/partie-lot.js "$T/Banc.app/Contents/Resources/"
codesign --force --deep --sign - "$T/Banc.app"
if [ -n "${GARDER:-}" ]; then rm -rf "$GARDER"; ditto "$T/Banc.app" "$GARDER"; fi   # pour les captures
CFFIXED_USER_HOME="$T/maison" RR_DEMO=articles RR_DEMO_NB="$NB" RR_BANC="$SORTIE" "$T/Banc.app/Contents/MacOS/RetroRevente" -"NSWindow Frame RetroRevente" "180 90 ${LARGEUR:-1440} ${HAUTEUR:-900} 0 0 1800 1130 " >/dev/null 2>&1 || true
cat "$SORTIE"

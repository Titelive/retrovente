#!/bin/sh
# Fabrique l'app iPhone RetroRevente, sur un Mac avec Xcode (le même code que l'app Mac, voir ios/project.yml).
#   sh ios/construire.sh               → compile pour le simulateur (vérification, sans signature)
#   sh ios/construire.sh testflight    → archive signée et envoyée sur TestFlight
# TestFlight : Xcode connecté au compte Apple Developer (Xcode > Réglages > Comptes), et l'app créée une fois dans
# App Store Connect avec l'identifiant fr.retrorevente.iphone. L'équipe est trouvée toute seule (certificat du trousseau),
# ou donnée par EQUIPE=XXXXXXXXXX.
set -eu
cd "$(dirname "$0")/.."
MODE=${1:-simulateur}
command -v xcodegen >/dev/null || { echo "Installation de XcodeGen…"; brew install xcodegen; }

# Fichiers de l'extension embarqués : exactement ceux de l'app Mac (mac/construire.sh).
rm -rf ios/build/web; mkdir -p ios/build/web/extension
cp extension/manifest.json extension/commun.js extension/lbc.js extension/stats.js extension/stats-page.js extension/appli.js extension/popup.html extension/popup.js ios/build/web/extension/
cp -R extension/img extension/icones extension/polices ios/build/web/extension/

export VERSION=$(tr -d ' \n' < mac/VERSION)
export BUILD=${BUILD:-$(date +%y%m%d%H%M)}
if [ -z "${EQUIPE:-}" ]; then
  # L'identifiant d'équipe est entre parenthèses dans les certificats « Developer ID » ou « Apple Distribution »
  # (celui d'« Apple Development » est l'identifiant de la personne, pas de l'équipe).
  EQUIPE=$(security find-identity -v -p codesigning 2>/dev/null | grep -E '"(Developer ID Application|Apple Distribution):' | grep -oE '\(([A-Z0-9]{10})\)"' | head -1 | tr -d '()"' || true)
fi
export EQUIPE=${EQUIPE:-}
xcodegen --spec ios/project.yml --project ios --quiet
echo "Projet prêt : ios/RetroRevente.xcodeproj (version $VERSION, build $BUILD, équipe ${EQUIPE:-aucune})"

case "$MODE" in
  simulateur)
    xcodebuild -project ios/RetroRevente.xcodeproj -scheme RetroRevente -configuration Debug \
      -destination 'generic/platform=iOS Simulator' -derivedDataPath ios/build/dd CODE_SIGNING_ALLOWED=NO build -quiet
    echo "Compilé pour le simulateur : ios/build/dd/Build/Products/Debug-iphonesimulator/RetroRevente.app"
    ;;
  testflight)
    [ -n "$EQUIPE" ] || { echo "❌ Équipe Apple introuvable : relance avec EQUIPE=XXXXXXXXXX (10 caractères, developer.apple.com > Membership)." >&2; exit 1; }
    AUTH=""
    # Sur GitHub : clé d'API App Store Connect (sinon, le compte connecté dans Xcode).
    if [ -n "${ASC_CLE_FICHIER:-}" ]; then AUTH="-authenticationKeyPath $ASC_CLE_FICHIER -authenticationKeyID $ASC_CLE_ID -authenticationKeyIssuerID $ASC_EMETTEUR"; fi
    rm -rf ios/build/RetroRevente.xcarchive ios/build/export
    # shellcheck disable=SC2086
    xcodebuild -project ios/RetroRevente.xcodeproj -scheme RetroRevente -configuration Release \
      -destination 'generic/platform=iOS' -archivePath ios/build/RetroRevente.xcarchive \
      -allowProvisioningUpdates $AUTH archive -quiet
    # shellcheck disable=SC2086
    xcodebuild -exportArchive -archivePath ios/build/RetroRevente.xcarchive -exportOptionsPlist ios/ExportOptions.plist \
      -exportPath ios/build/export -allowProvisioningUpdates $AUTH
    echo "✅ Envoyée sur TestFlight (version $VERSION, build $BUILD). Elle apparaît dans l'app TestFlight après le traitement d'Apple (5 à 15 minutes)."
    ;;
  *) echo "Usage : sh ios/construire.sh [simulateur|testflight]" >&2; exit 1 ;;
esac

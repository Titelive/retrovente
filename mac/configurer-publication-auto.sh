#!/bin/bash
# Une seule fois, depuis le Mac de Titelive : rend la publication de l'app Mac 100 % automatique.
#
#   bash mac/configurer-publication-auto.sh
#
# 1. exporte le certificat « Developer ID Application » du Trousseau (macOS peut demander le mot de passe de session) ;
# 2. demande l'identifiant Apple et un mot de passe pour app (account.apple.com → Connexion et sécurité →
#    Mots de passe pour app), et vérifie auprès d'Apple qu'ils marchent ;
# 3. les range dans les secrets du dépôt GitHub (rien n'est écrit ailleurs, le fichier exporté est effacé) ;
# 4. publie une dernière fois depuis ce Mac (mac/publier-mise-a-jour.sh), pour que l'app installée sache lire les
#    versions publiées par GitHub.
# Ensuite, chaque PR fusionnée sur main est compilée, signée, notarisée et publiée par GitHub : l'app se met à jour seule.
set -euo pipefail
cd "$(dirname "$0")/.."
DEPOT=Titelive/retrovente
IDENTITE="Developer ID Application: Julien Schouller (FGXU3MTVF3)"
EQUIPE=FGXU3MTVF3

command -v gh >/dev/null || { echo "❌ Il faut l'outil gh (brew install gh)." >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "❌ Connecte d'abord gh : gh auth login" >&2; exit 1; }
security find-identity -v -p codesigning | grep -qF "\"$IDENTITE\"" || { echo "❌ Certificat « $IDENTITE » introuvable dans le Trousseau." >&2; exit 1; }

echo "▶ Identifiant Apple (adresse e-mail du compte développeur) :"
read -r APPLE_ID
echo "▶ Mot de passe pour app (xxxx-xxxx-xxxx-xxxx), créé sur account.apple.com → Connexion et sécurité → Mots de passe pour app :"
read -rs APPLE_MDP_APP; echo
echo "▶ Vérification auprès d'Apple…"
xcrun notarytool history --apple-id "$APPLE_ID" --password "$APPLE_MDP_APP" --team-id "$EQUIPE" >/dev/null \
  || { echo "❌ Apple refuse cet identifiant ou ce mot de passe pour app. Rien n'a été enregistré." >&2; exit 1; }

echo "▶ Export du certificat (macOS peut demander ton mot de passe de session, clique « Toujours autoriser » ou « Autoriser »)…"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
MDP=$(openssl rand -hex 16)
security export -k "$HOME/Library/Keychains/login.keychain-db" -t identities -f pkcs12 -P "$MDP" -o "$TMP/cert.p12"

echo "▶ Enregistrement des secrets GitHub…"
base64 -i "$TMP/cert.p12" | gh secret set MAC_CERTIFICAT_P12 -R "$DEPOT"
printf %s "$MDP" | gh secret set MAC_CERTIFICAT_MDP -R "$DEPOT"
printf %s "$APPLE_ID" | gh secret set APPLE_ID -R "$DEPOT"
printf %s "$APPLE_MDP_APP" | gh secret set APPLE_MDP_APP -R "$DEPOT"
printf %s "$EQUIPE" | gh secret set APPLE_EQUIPE -R "$DEPOT"
echo "✓ Secrets enregistrés."

echo "▶ Dernière publication depuis ce Mac…"
bash mac/publier-mise-a-jour.sh
echo "✓ C'est fini. Désormais, chaque fusion sur main publie toute seule une version signée et notarisée."

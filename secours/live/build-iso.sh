#!/bin/bash
# Construit dist/Atelys-Secours.iso, le système de démarrage de la clé.
# À lancer en root sur Debian 13 (ou dans le conteneur prévu par .github/workflows/construire.yml).
# Durée : 15 à 30 minutes, connexion Internet nécessaire. Taille obtenue : environ 1 Go.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(dirname "$HERE")
WORK=${WORK:-/tmp/recupfacile-live}

if [ "$(id -u)" != 0 ]; then
    echo "À lancer en administrateur : sudo $0" >&2
    exit 1
fi
command -v lb >/dev/null || { apt-get update && apt-get install -y live-build; }

rm -rf "$WORK"
mkdir -p "$WORK"
cp -a "$HERE/auto" "$HERE/config" "$WORK/"
chmod +x "$WORK/auto/config" "$WORK"/config/hooks/normal/*.hook.chroot
mkdir -p "$WORK/config/includes.chroot_after_packages/opt/recupfacile"
cp -a "$ROOT/recupfacile" "$WORK/config/includes.chroot_after_packages/opt/recupfacile/"
find "$WORK" -name __pycache__ -prune -exec rm -rf {} +

cd "$WORK"
lb clean --purge >/dev/null 2>&1 || true
lb config
lb build

mkdir -p "$ROOT/dist"
mv -f "$WORK"/live-image-amd64.hybrid.iso "$ROOT/dist/Atelys-Secours.iso"
echo "Terminé : $ROOT/dist/Atelys-Secours.iso"

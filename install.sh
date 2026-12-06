#!/usr/bin/env bash
# Installe le lanceur dans ~/.local/opt/wartune et ajoute l'entrée « Wartune » au menu.
# Aucun droit administrateur requis. Autre dossier : WARTUNE_PREFIX=/chemin ./install.sh
set -euo pipefail

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="${WARTUNE_PREFIX:-$HOME/.local/opt/wartune}"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"

mkdir -p "$DEST" "$APPS"
install -m 755 "$SRC/wartune.sh" "$DEST/wartune.sh"
install -m 644 "$SRC/wt-proxy.py" "$DEST/wt-proxy.py"

cat > "$APPS/wartune.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Wartune
Comment=Wartune (lecteur Flash Linux + relais local)
Exec="$DEST/wartune.sh"
Icon=applications-games
Categories=Game;
Terminal=false
EOF

echo "Installé dans $DEST"
echo "Entrée de menu : $APPS/wartune.desktop"
echo "Lecteur Flash attendu : ${WARTUNE_FP:-$HOME/.local/opt/flashplayer/flashplayer} (voir le README)"

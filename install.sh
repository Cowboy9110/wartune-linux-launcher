#!/usr/bin/env bash
# Wartune on Linux - installer. Sets up everything needed to play:
#   1. the launcher and a "Wartune" entry in the applications menu
#   2. Adobe Flash Player 32 standalone ("projector"), downloaded from Adobe's server or
#      from the Internet Archive, and checked against a known SHA-256
#   3. the system libraries the Flash player needs (asks before using sudo)
#
# Usage: ./install.sh [--yes] [--no-deps] [--no-flash] [--launch|--no-launch] [--no-desktop-icon]
#   --yes              install system packages without asking
#   --no-deps          never touch system packages, only report what is missing
#   --no-flash         do not download the Flash player
#   --launch           start the game when the installation is done, without asking
#   --no-launch        do not offer to start the game
#   --no-desktop-icon  do not put a "Wartune" icon on the desktop
# One command, without cloning the repository (it downloads the rest by itself):
#   bash -c "$(curl -fsSL https://raw.githubusercontent.com/Cowboy9110/wartune-linux-launcher/main/install.sh)"
# Environment:
#   WARTUNE_PREFIX      launcher directory (default ~/.local/opt/wartune)
#   WARTUNE_FP_DIR      Flash player directory (default ~/.local/opt/flashplayer)
#   WARTUNE_FP_TARBALL  local flash_player_sa_linux.x86_64.tar.gz to use instead of downloading
#   WARTUNE_REF         branch or tag to download in one-command mode (default main)
#   WARTUNE_LANG        en or fr (default: from the system locale)
set -euo pipefail

REPO="Cowboy9110/wartune-linux-launcher"
case "${WARTUNE_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}" in fr*) L=fr ;; *) L=en ;; esac
m()    { if [ "$L" = fr ]; then printf '%s\n' "$2"; else printf '%s\n' "$1"; fi; }   # m "English" "Français"
die()  { m "$@" >&2; exit 1; }

# One-command mode: this script was run on its own (curl ... | bash, bash -c "$(curl ...)"),
# without the rest of the repository next to it. Download the repository, then run its
# installer, with the terminal as input so that questions can still be answered.
SELF="${BASH_SOURCE[0]:-}"; SRC=""
if [ -n "$SELF" ] && [ -f "$SELF" ]; then SRC="$(cd "$(dirname "$SELF")" && pwd)"; fi
if [ -z "$SRC" ] || [ ! -f "$SRC/wartune.sh" ] || [ ! -f "$SRC/wt-proxy.py" ]; then
  command -v curl >/dev/null 2>&1 && command -v tar >/dev/null 2>&1 \
    || die "curl and tar are needed. Install them, then run this command again." \
           "curl et tar sont nécessaires. Installez-les, puis relancez cette commande."
  BOOT="$(mktemp -d)"
  m "Downloading the Wartune launcher (github.com/$REPO)..." \
    "Téléchargement du lanceur Wartune (github.com/$REPO)..."
  curl -fsSL --retry 2 "https://codeload.github.com/$REPO/tar.gz/${WARTUNE_REF:-main}" \
    | tar xz -C "$BOOT" --strip-components=1 \
    || { rm -rf "$BOOT"; die "Download failed. Check your connection and try again." \
                             "Téléchargement impossible. Vérifiez votre connexion et réessayez."; }
  export WARTUNE_BOOTSTRAP_DIR="$BOOT"
  if [ ! -t 0 ] && { : </dev/tty; } 2>/dev/null; then exec bash "$BOOT/install.sh" "$@" </dev/tty; fi
  exec bash "$BOOT/install.sh" "$@"
fi

DEST="${WARTUNE_PREFIX:-$HOME/.local/opt/wartune}"
FPDIR="${WARTUNE_FP_DIR:-$HOME/.local/opt/flashplayer}"
FP="$FPDIR/flashplayer"
APPS="${XDG_DATA_HOME:-$HOME/.local/share}/applications"

# Last Flash Player release (32.0.0.465): Adobe's own download server first, then the copy
# the Internet Archive made of that same file. Either way the SHA-256 below must match.
FP_URLS='https://fpdownload.macromedia.com/pub/flashplayer/updaters/32/flash_player_sa_linux.x86_64.tar.gz
https://web.archive.org/web/20210101010701id_/https://fpdownload.macromedia.com/pub/flashplayer/updaters/32/flash_player_sa_linux.x86_64.tar.gz'
FP_TGZ_SHA256='883f7aa23301fc80de879501157533a4acdbfee0721ed7c57676dc032fdf96c3'
FP_BIN_SHA256='0bdd5116aa4e8dc88fb9e705c85c1f7ef4a29415ffb9b2132a3eb1aeafaae7b0'

have() { command -v "$1" >/dev/null 2>&1; }
sha()  { sha256sum "$1" | cut -d' ' -f1; }

# Temporary files: the Flash download, and the repository copy of the one-command mode
TMP=""
cleanup() {
  [ -z "$TMP" ] || rm -rf "$TMP"
  if [ -n "${WARTUNE_BOOTSTRAP_DIR:-}" ] && [ "$WARTUNE_BOOTSTRAP_DIR" = "$SRC" ]; then rm -rf "$SRC"; fi
}
trap cleanup EXIT

YES=0; DEPS=1; FLASH=1; LAUNCH=ask; ICON=1
for a in "$@"; do
  case "$a" in
    --yes|-y)   YES=1 ;;
    --no-deps)  DEPS=0 ;;
    --no-flash) FLASH=0 ;;
    --launch)   LAUNCH=yes ;;
    --no-launch) LAUNCH=no ;;
    --no-desktop-icon) ICON=0 ;;
    -h|--help)  sed -n '2,22s/^# \{0,1\}//p' "$SRC/install.sh"; exit 0 ;;
    *)          die "Unknown option: $a (see --help)" "Option inconnue : $a (voir --help)" ;;
  esac
done

[ "$(uname -s)" = Linux ] || die "This installer is for Linux." "Cet installateur est prévu pour Linux."
[ "$(uname -m)" = x86_64 ] || die \
  "Adobe only released the Linux Flash player for x86_64 (this machine: $(uname -m))." \
  "Adobe n'a publié le lecteur Flash Linux que pour x86_64 (cette machine : $(uname -m))."

# --- System packages ---------------------------------------------------------------
PM=""
for p in apt-get dnf pacman zypper; do if have "$p"; then PM="$p"; break; fi; done

pick() {   # apt only: first of the given package names that can actually be installed
  local c info
  for c in "$@"; do
    info="$(LC_ALL=C apt-cache policy "$c" 2>/dev/null || true)"
    if grep -Eq 'Candidate: *[^ (]' <<<"$info"; then echo "$c"; return; fi
  done
  echo "$1"
}
tool_packages() {   # packages providing the commands given as arguments
  local t out=""
  for t in "$@"; do
    case "$PM:$t" in
      pacman:python3)  out="$out python" ;;
      apt-get:curl)    out="$out curl ca-certificates" ;;
      *:sha256sum)     out="$out coreutils" ;;
      *)               out="$out $t" ;;
    esac
  done
  echo "$out"
}
lib_packages() {   # what the Flash player links against or loads at run time
  case "$PM" in
    apt-get) echo "$(pick libgtk2.0-0t64 libgtk2.0-0) libnss3 $(pick libasound2t64 libasound2) $(pick libcurl4t64 libcurl4) libgl1" ;;
    dnf)     echo "gtk2 nss alsa-lib libcurl mesa-libGL" ;;
    pacman)  # GTK 2 left Arch's official repositories for the AUR: only ask pacman for it if it has it
             echo "$(pacman -Si gtk2 >/dev/null 2>&1 && echo gtk2) nss alsa-lib curl libglvnd libx11 libxcursor libxrender fontconfig freetype2 gdk-pixbuf2 pango" ;;
    zypper)  echo "libgtk-2_0-0 mozilla-nss libasound2 libcurl4 Mesa-libGL1" ;;
  esac
}
install_pkgs() {   # $@ = packages; returns 1 when they were not installed
  [ $# -gt 0 ] || return 0
  local cmd a
  case "$PM" in
    apt-get) cmd="apt-get install -y --no-install-recommends $*" ;;
    dnf)     cmd="dnf install -y $*" ;;
    pacman)  cmd="pacman -S --needed --noconfirm $*" ;;
    zypper)  cmd="zypper --non-interactive install $*" ;;
    *)       m "No supported package manager found (apt, dnf, pacman, zypper). Install the equivalent of: $*" \
               "Aucun gestionnaire de paquets reconnu (apt, dnf, pacman, zypper). Installez l'équivalent de : $*"
             return 1 ;;
  esac
  if [ "$DEPS" = 0 ]; then
    m "Skipped (--no-deps). To do it yourself, as root:  $cmd" \
      "Ignoré (--no-deps). À faire vous-même, en root :  $cmd"
    return 1
  fi
  if [ "$(id -u)" != 0 ]; then
    if ! have sudo; then
      m "sudo not found. Run as root, then start ./install.sh again:  $cmd" \
        "sudo introuvable. Lancez en root, puis relancez ./install.sh :  $cmd"
      return 1
    fi
    if [ "$YES" != 1 ]; then
      if [ ! -t 0 ]; then
        m "Run this, then start ./install.sh again (or use --yes):  sudo $cmd" \
          "Lancez ceci, puis relancez ./install.sh (ou utilisez --yes) :  sudo $cmd"
        return 1
      fi
      m "This needs administrator rights:" "Ceci demande les droits administrateur :"
      echo "    sudo $cmd"
      read -r -p "$(m "Run it now? [y/N] " "L'exécuter maintenant ? [o/N] ")" a
      case "$a" in y|Y|yes|o|O|oui) ;; *) return 1 ;; esac
    fi
    cmd="sudo $cmd"
  fi
  # shellcheck disable=SC2086  # word splitting wanted
  DEBIAN_FRONTEND=noninteractive $cmd
}

# --- 0. Tools the installer and the launcher need ------------------------------------
MISSING=""
for t in curl python3 tar gzip sha256sum; do have "$t" || MISSING="$MISSING $t"; done
if [ -n "$MISSING" ]; then
  m "Missing tools:$MISSING" "Outils manquants :$MISSING"
  # shellcheck disable=SC2046,SC2086
  install_pkgs $(tool_packages $MISSING) || die "Install them, then run ./install.sh again." \
                                                "Installez-les, puis relancez ./install.sh."
fi

# --- 1. Launcher + menu entry ----------------------------------------------------------
mkdir -p "$DEST" "$APPS"
install -m 755 "$SRC/wartune.sh" "$DEST/wartune.sh"
install -m 644 "$SRC/wt-proxy.py" "$DEST/wt-proxy.py"
cat > "$APPS/wartune.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Wartune
Comment=Wartune (Linux Flash player + local relay)
Comment[fr]=Wartune (lecteur Flash Linux + relais local)
Exec="$DEST/wartune.sh"
Icon=applications-games
Categories=Game;
Terminal=false
EOF
m "[1/3] Launcher installed in $DEST (menu entry: $APPS/wartune.desktop)" \
  "[1/3] Lanceur installé dans $DEST (entrée de menu : $APPS/wartune.desktop)"

# Desktop icon: one double-click starts the game. KDE wants the file executable, GNOME
# (desktop icons extension) wants it marked as trusted.
DESK="$(xdg-user-dir DESKTOP 2>/dev/null || true)"
if [ "$ICON" = 1 ] && [ -n "$DESK" ] && [ "$DESK" != "$HOME" ] && [ -d "$DESK" ]; then
  install -m 755 "$APPS/wartune.desktop" "$DESK/wartune.desktop"
  if have gio; then gio set "$DESK/wartune.desktop" metadata::trusted true 2>/dev/null || true; fi
  m "      Desktop icon: $DESK/wartune.desktop" "      Icône sur le bureau : $DESK/wartune.desktop"
fi

# --- 2. Flash player ---------------------------------------------------------------------
if [ "$FLASH" = 0 ]; then
  m "[2/3] Flash player: skipped (--no-flash)" "[2/3] Lecteur Flash : ignoré (--no-flash)"
elif [ -x "$FP" ] && [ "$(sha "$FP")" = "$FP_BIN_SHA256" ]; then
  m "[2/3] Flash player already installed: $FP" "[2/3] Lecteur Flash déjà installé : $FP"
else
  TMP="$(mktemp -d)"
  if [ -n "${WARTUNE_FP_TARBALL:-}" ]; then
    cp "$WARTUNE_FP_TARBALL" "$TMP/fp.tar.gz"
  else
    m "[2/3] Downloading the Flash player (8 MB)..." "[2/3] Téléchargement du lecteur Flash (8 Mo)..."
    GOT=0
    for u in $FP_URLS; do
      if curl -fL --retry 2 --retry-delay 5 --connect-timeout 20 -sS -o "$TMP/fp.tar.gz" "$u" \
         && [ "$(sha "$TMP/fp.tar.gz")" = "$FP_TGZ_SHA256" ]; then GOT=1; break; fi
      m "      not available from ${u%%/pub/*}, trying the next source" \
        "      indisponible depuis ${u%%/pub/*}, essai de la source suivante" >&2
    done
    [ "$GOT" = 1 ] || die \
      "Download failed. Get flash_player_sa_linux.x86_64.tar.gz yourself and run: WARTUNE_FP_TARBALL=/path/to/it ./install.sh" \
      "Téléchargement impossible. Procurez-vous flash_player_sa_linux.x86_64.tar.gz et lancez : WARTUNE_FP_TARBALL=/chemin/du/fichier ./install.sh"
  fi
  [ "$(sha "$TMP/fp.tar.gz")" = "$FP_TGZ_SHA256" ] || die \
    "Checksum mismatch: this is not the expected Flash player archive. Nothing was installed from it." \
    "Empreinte incorrecte : ce n'est pas l'archive du lecteur Flash attendue. Rien n'en a été installé."
  mkdir -p "$FPDIR"
  tar xzf "$TMP/fp.tar.gz" -C "$FPDIR"
  chmod +x "$FP"
  [ "$(sha "$FP")" = "$FP_BIN_SHA256" ] || die "Unexpected Flash player binary after extraction." \
                                              "Binaire du lecteur Flash inattendu après extraction."
  m "[2/3] Flash player installed and verified: $FP" "[2/3] Lecteur Flash installé et vérifié : $FP"
fi

# A Flash player outside the default folder: tell the launcher where it is
if [ "$FPDIR" != "$HOME/.local/opt/flashplayer" ] && [ -x "$FP" ]; then
  CONF="${XDG_CONFIG_HOME:-$HOME/.config}/wartune/config"
  mkdir -p "$(dirname "$CONF")"; touch "$CONF"
  { grep -v '^WARTUNE_FP=' "$CONF" || true; printf 'WARTUNE_FP=%s\n' "$(cd "$FPDIR" && pwd)/flashplayer"; } > "$CONF.tmp"
  mv "$CONF.tmp" "$CONF"
  m "      Flash player path saved in $CONF" "      Chemin du lecteur Flash enregistré dans $CONF"
fi

# Back in the default folder: forget a saved Flash player path that no longer works
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/wartune/config"
if [ "$FPDIR" = "$HOME/.local/opt/flashplayer" ] && [ -x "$FP" ] && [ -f "$CONF" ] && grep -q '^WARTUNE_FP=' "$CONF"; then
  OLD="$(sed -n 's/^WARTUNE_FP=//p' "$CONF" | head -n 1)"
  if [ ! -x "${OLD%$'\r'}" ]; then
    { grep -v '^WARTUNE_FP=' "$CONF" || true; } > "$CONF.tmp"
    mv "$CONF.tmp" "$CONF"
    m "      Old Flash player path removed from $CONF" "      Ancien chemin du lecteur Flash retiré de $CONF"
  fi
fi

# --- 3. Libraries the Flash player needs -------------------------------------------------
missing_libs() {
  local ldc l out=""
  ldc="$(ldconfig -p 2>/dev/null || /sbin/ldconfig -p 2>/dev/null || true)"
  out="$(ldd "$FP" 2>/dev/null | awk '/not found/ {print $1}' | tr '\n' ' ')"
  for l in libnss3.so libasound.so.2 libcurl.so.4 libGL.so.1; do   # loaded at run time, invisible to ldd
    grep -qF "$l (" <<<"$ldc" || out="$out$l "
  done
  echo "$out" | tr ' ' '\n' | sort -u | tr '\n' ' ' | sed 's/^ *//'
}
if [ ! -x "$FP" ]; then
  m "[3/3] Libraries: not checked (no Flash player in $FPDIR)" \
    "[3/3] Bibliothèques : non vérifiées (pas de lecteur Flash dans $FPDIR)"
else
  ML="$(missing_libs)"
  if [ -n "$ML" ]; then
    m "[3/3] Libraries missing for the Flash player: $ML" \
      "[3/3] Bibliothèques manquantes pour le lecteur Flash : $ML"
    # shellcheck disable=SC2046
    install_pkgs $(lib_packages) || true
    ML="$(missing_libs)"
    if [ -n "$ML" ] && [ "$PM" = pacman ] && [[ "$ML" == *libgtk-x11-2.0* ]]; then
      m "GTK 2 is no longer in Arch's official repositories: install the gtk2 package from the AUR." \
        "GTK 2 n'est plus dans les dépôts officiels d'Arch : installez le paquet gtk2 depuis l'AUR." >&2
    fi
    [ -z "$ML" ] || die \
      "Still missing: $ML
Install the packages providing them (GTK 2, NSS, ALSA, libcurl, OpenGL), then run ./install.sh again." \
      "Toujours manquantes : $ML
Installez les paquets qui les fournissent (GTK 2, NSS, ALSA, libcurl, OpenGL), puis relancez ./install.sh."
  fi
  m "[3/3] All libraries needed by the Flash player are present." \
    "[3/3] Toutes les bibliothèques nécessaires au lecteur Flash sont présentes."
fi

echo
m "Done. Start the game: \"Wartune\" on the desktop or in the applications menu, or $DEST/wartune.sh
It asks for your account once, then opens the server you last played on." \
  "Terminé. Lancez le jeu : « Wartune » sur le bureau ou dans le menu des applications, ou $DEST/wartune.sh
Il demande votre compte une fois, puis ouvre le dernier serveur sur lequel vous avez joué."

# Start the game right away: asked in a graphical session (unless --yes or --no-launch),
# or without asking with --launch. The game runs detached from this terminal, unless there
# is neither kdialog nor zenity to ask for the account.
if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && [ -x "$FP" ]; then
  if [ "$LAUNCH" = ask ] && [ "$YES" != 1 ] && [ -t 0 ]; then
    read -r -p "$(m "Start the game now? [Y/n] " "Lancer le jeu maintenant ? [O/n] ")" a || a=n
    case "$a" in ""|y|Y|yes|o|O|oui) LAUNCH=yes ;; esac
  fi
  if [ "$LAUNCH" = yes ]; then
    m "Starting Wartune..." "Lancement de Wartune..."
    if ! have kdialog && ! have zenity && [ -t 0 ]; then
      "$DEST/wartune.sh" || true   # it can only ask its questions here, in this terminal
    elif have setsid; then setsid -f "$DEST/wartune.sh" >/dev/null 2>&1 </dev/null
    else nohup "$DEST/wartune.sh" >/dev/null 2>&1 </dev/null & fi
  fi
fi

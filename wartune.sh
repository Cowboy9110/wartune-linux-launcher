#!/usr/bin/env bash
# Wartune on Linux: standalone Flash player + local relay (no Wine).
#  1) sign in to 7Road  2) get the game address for the chosen server
#  3) local relay (HTTP -> HTTPS, a single origin for Flash)  4) Flash player
#
# Settings, as environment variables or KEY=value lines in ~/.config/wartune/config:
#   WARTUNE_SID       server id (asked on first start, then remembered)
#   WARTUNE_USER      account name (otherwise keyring, otherwise asked)
#   WARTUNE_PASS      password (environment only, never read from the file)
#   WARTUNE_FP        Flash player (default ~/.local/opt/flashplayer/flashplayer)
#   WARTUNE_PORT      local relay port (default 8766)
#   WARTUNE_LOG       relay log file (default: none)
#   WARTUNE_NO_STORE  1 = never read or write the keyring
#   WARTUNE_LANG      en or fr (default: from the system locale)
set -euo pipefail

DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/wartune/config"
GID=25   # Wartune's game id on wartune.wan.com
UA='Mozilla/5.0 (Windows NT 6.1; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0 Safari/537.36'

# Settings file: the environment wins, and the password is never read from it.
if [ -f "$CONF" ]; then
  while IFS='=' read -r k v || [ -n "$k" ]; do
    v="${v%$'\r'}"
    case "$k" in
      WARTUNE_SID|WARTUNE_USER|WARTUNE_FP|WARTUNE_PORT|WARTUNE_LOG|WARTUNE_NO_STORE|WARTUNE_LANG)
        [ -n "${!k:-}" ] || printf -v "$k" '%s' "$v" ;;
    esac
  done < "$CONF"
fi
FP="${WARTUNE_FP:-$HOME/.local/opt/flashplayer/flashplayer}"
SID="${WARTUNE_SID:-}"
PORT="${WARTUNE_PORT:-8766}"
LOG="${WARTUNE_LOG:-/dev/null}"

case "${WARTUNE_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}" in fr*) L=fr ;; *) L=en ;; esac
m()    { if [ "$L" = fr ]; then printf '%s\n' "$2"; else printf '%s\n' "$1"; fi; }   # m "English" "Français"
have() { command -v "$1" >/dev/null 2>&1; }
quit() { [ "$1" != 3 ] || exit 1; exit 0; }   # 3 = no way to ask, anything else = cancelled by the user

usage() {
  m "Usage:
  wartune.sh                     start the game
  wartune.sh --servers [filter]  list the servers and their id (sid)
  wartune.sh --forget            erase the account saved in the keyring
  wartune.sh --help

The first start asks for the server id and for your account, then remembers them.
Settings: environment variables or KEY=value lines in $CONF
  WARTUNE_SID, WARTUNE_USER, WARTUNE_PASS (environment only), WARTUNE_FP, WARTUNE_PORT,
  WARTUNE_LOG, WARTUNE_NO_STORE=1, WARTUNE_LANG=en|fr" \
    "Usage :
  wartune.sh                     lance le jeu
  wartune.sh --servers [filtre]  liste les serveurs et leur identifiant (sid)
  wartune.sh --forget            efface le compte enregistré dans le coffre-fort
  wartune.sh --help

Le premier lancement demande l'identifiant du serveur et votre compte, puis s'en souvient.
Réglages : variables d'environnement ou lignes CLE=valeur dans $CONF
  WARTUNE_SID, WARTUNE_USER, WARTUNE_PASS (environnement uniquement), WARTUNE_FP, WARTUNE_PORT,
  WARTUNE_LOG, WARTUNE_NO_STORE=1, WARTUNE_LANG=en|fr"
}

# --- Dialogs: kdialog, else zenity, else the terminal ----------------------------------
say_err() {
  if have kdialog; then kdialog --title Wartune --error "$1" 2>/dev/null || echo "$1" >&2
  elif have zenity; then zenity --error --title=Wartune --text="$1" 2>/dev/null || echo "$1" >&2
  else echo "$1" >&2; fi
}
err() { say_err "$(m "$@")"; exit 1; }
no_input() { m "No way to ask (kdialog, zenity or a terminal)." "Aucun moyen de saisie (kdialog, zenity ou terminal)." >&2; }
prompt_text() {   # $1 = question, $2 = suggested value
  if have kdialog; then kdialog --title Wartune --inputbox "$1" "$2"
  elif have zenity; then zenity --entry --title=Wartune --text="$1" --entry-text="$2"
  elif [ -t 0 ]; then local a; read -r -p "$1 [$2]: " a; printf '%s\n' "${a:-$2}"
  else no_input; return 3; fi
}
prompt_secret() {   # $1 = question
  if have kdialog; then kdialog --title Wartune --password "$1"
  elif have zenity; then zenity --password --title="Wartune - $1"
  elif [ -t 0 ]; then local a; read -r -s -p "$1: " a; echo >&2; printf '%s\n' "$a"
  else no_input; return 3; fi
}

servers() {   # $1 = optional filter (id, name or platform)
  curl -fsS -A "$UA" "https://wartune.wan.com/index/getServerListByGid?gid=$GID" \
  | python3 -I -c '
import json, sys
flt = sys.argv[1].lower()
d = json.load(sys.stdin)
rows = []
for plat, lst in d["server"].items():
    for s in lst:
        rows.append((str(s.get("platform_name") or d["plat"].get(plat, plat)),
                     str(s["servername"]), str(s["sid"])))
print("%6s  %-16s %s" % ("sid", sys.argv[2], sys.argv[3]))
for plat, name, sid in sorted(rows):
    if flt in ("%s %s %s" % (sid, plat, name)).lower():
        print("%6s  %-16s %s" % (sid, plat, name))
' "${1:-}" "$(m platform plateforme)" "$(m server serveur)"
}

have curl || err "curl is required. Run ./install.sh." "curl est requis. Lancez ./install.sh."
have python3 || err "python3 is required. Run ./install.sh." "python3 est requis. Lancez ./install.sh."

case "${1:-}" in
  --servers)   servers "${2:-}"; exit 0 ;;
  -h|--help)   usage; exit 0 ;;
  ""|--forget) ;;
  *)           m "Unknown option: $1 (see --help)" "Option inconnue : $1 (voir --help)" >&2; exit 2 ;;
esac

# --- Keyring: KWallet ("Wartune" folder), else libsecret (secret-tool) ------------------
# With neither, nothing is saved: the account is asked on every start.
STORE=none
KW=(qdbus6 org.kde.kwalletd6 /modules/kwalletd6 org.kde.KWallet)
KH=-1
if [ "${WARTUNE_NO_STORE:-0}" != 1 ]; then
  if have qdbus6 && KH="$("${KW[@]}".open kdewallet 0 wartune 2>/dev/null)" \
     && [[ "$KH" =~ ^[0-9]+$ ]]; then
    STORE=kwallet
  elif have secret-tool; then
    STORE=libsecret
  fi
fi
store_read() {
  case "$STORE" in
    kwallet)   "${KW[@]}".readPassword "$KH" Wartune "$1" wartune 2>/dev/null || true ;;
    libsecret) secret-tool lookup application wartune-launcher field "$1" 2>/dev/null || true ;;
  esac
}
store_write() {
  case "$STORE" in
    kwallet)   "${KW[@]}".createFolder "$KH" Wartune wartune >/dev/null
               "${KW[@]}".writePassword "$KH" Wartune "$1" "$2" wartune >/dev/null ;;
    libsecret) printf '%s' "$2" | secret-tool store --label="Wartune ($1)" \
                 application wartune-launcher field "$1" ;;
  esac
}
store_forget() {
  case "$STORE" in
    kwallet)   for k in user pass; do
                 "${KW[@]}".removeEntry "$KH" Wartune "$k" wartune >/dev/null 2>&1 || true
               done ;;
    libsecret) secret-tool clear application wartune-launcher 2>/dev/null || true ;;
    none)      m "No keyring in use: nothing to erase." "Aucun coffre-fort utilisé : rien à effacer."; return ;;
  esac
  m "Account erased from the keyring ($STORE)." "Compte effacé du coffre-fort ($STORE)."
}

conf_set() {   # $1 = key, $2 = value
  mkdir -p "$(dirname "$CONF")"; touch "$CONF"
  { grep -v "^$1=" "$CONF" || true; printf '%s=%s\n' "$1" "$2"; } > "$CONF.tmp"
  mv "$CONF.tmp" "$CONF"
}

[ "${1:-}" != --forget ] || { store_forget; exit 0; }

[ -x "$FP" ] || err "Flash player not found: $FP
Run ./install.sh from the repository, or set WARTUNE_FP to its path." \
  "Lecteur Flash introuvable : $FP
Lancez ./install.sh depuis le dépôt, ou indiquez son chemin avec WARTUNE_FP."
LIBS="$(ldd "$FP" 2>/dev/null | awk '/not found/ {print $1}' | tr '\n' ' ' || true)"
[ -z "$LIBS" ] || err "The Flash player cannot start, libraries are missing: $LIBS
Run ./install.sh from the repository to install them." \
  "Le lecteur Flash ne peut pas démarrer, il manque des bibliothèques : $LIBS
Lancez ./install.sh depuis le dépôt pour les installer."

# Server: asked once, then kept in the settings file
if [ -z "$SID" ]; then
  SID="$(prompt_text "$(m "Server id (sid). To list them: wartune.sh --servers" \
                          "Identifiant du serveur (sid). Pour la liste : wartune.sh --servers")" "")" || quit $?
  [[ "$SID" =~ ^[0-9]+$ ]] || err "Invalid server id: \"$SID\". Expected a number (see wartune.sh --servers)." \
                                  "Identifiant de serveur invalide : « $SID ». Attendu : un nombre (voir wartune.sh --servers)."
  conf_set WARTUNE_SID "$SID"
fi
[[ "$SID" =~ ^[0-9]+$ ]] || err "Invalid WARTUNE_SID: \"$SID\". Expected a number (see wartune.sh --servers)." \
                                "WARTUNE_SID invalide : « $SID ». Attendu : un nombre (voir wartune.sh --servers)."

JAR="$(mktemp)"; RELAY=""
trap 'rm -f "$JAR"; [ -z "$RELAY" ] || kill "$RELAY" 2>/dev/null || true' EXIT

enc() { python3 -I -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1],safe=""))' "$1"; }
login() {
  R="$(curl -s -c "$JAR" -b "$JAR" -A "$UA" \
    "https://7.wan.com/accounts/checklogin.html?cn=$(enc "$USER_NAME")&pwd=$(enc "$PASS")&jsonpcallback=cb")"
  echo "$R" | grep -q '"state":"1"'
}
ask() {   # $1 = optional line shown above the question
  USER_NAME="$(prompt_text "${1:-}$(m "Account name" "Identifiant du compte")" "${USER_NAME:-}")" || quit $?
  PASS="$(prompt_secret "$(m "Password for $USER_NAME" "Mot de passe pour $USER_NAME")")" || quit $?
}

# Account: environment, else keyring, else asked
USER_NAME="${WARTUNE_USER:-$(store_read user)}"; PASS="${WARTUNE_PASS:-$(store_read pass)}"
[ -n "$USER_NAME" ] && [ -n "$PASS" ] || ask
until login; do
  MSG="$(echo "$R" | grep -o '"msg":"[^"]*"' | cut -d'"' -f4 || true)"
  [ -n "$R" ] || MSG="$(m "no answer from 7.wan.com" "pas de réponse de 7.wan.com")"
  ask "$(m "Sign-in refused (${MSG:-error})." "Connexion refusée (${MSG:-erreur}).")
"
done
store_write user "$USER_NAME" || true
store_write pass "$PASS" || true
unset PASS

G="$(curl -s -c "$JAR" -b "$JAR" -A "$UA" "https://wartune.wan.com/index/get_game_url/?sid=$SID" \
  | python3 -I -c 'import json,sys;print(json.load(sys.stdin)["data"] or "")' 2>/dev/null || true)"
[ -n "$G" ] || err "Could not get the game address for server $SID (see wartune.sh --servers)." \
                   "Impossible d'obtenir l'adresse du serveur $SID (voir wartune.sh --servers)."
ORIGIN="$(echo "$G" | grep -oE '^https://[^/]+' || true)"
[ -n "$ORIGIN" ] || err "Unexpected game address for server $SID." "Adresse de jeu inattendue pour le serveur $SID."

# Local relay (restarted on every start, so it always follows the right game server)
pkill -f "wt-proxy.py .* $PORT " 2>/dev/null || true
python3 -I "$DIR/wt-proxy.py" "$ORIGIN" "$PORT" "$LOG" &
RELAY=$!
for _ in $(seq 20); do curl -s -o /dev/null "http://127.0.0.1:$PORT/crossdomain.xml" && break; sleep 0.2; done

# Browser mode: no desktopType=1 (that one is for the Windows client only)
URL="http://127.0.0.1:$PORT${G#"$ORIGIN"}"
URL="${URL/game.jsp/Loading.swf}&rnd=$(date +%s)"
"$FP" "$URL" || true

#!/usr/bin/env bash
# Wartune on Linux: standalone Flash player + local relay (no Wine).
#  1) sign in to 7Road  2) get the game address for the server
#  3) local relay (HTTP -> HTTPS, a single origin for Flash)  4) Flash player
#
# The server is the one last played with the account; an account that never played picks
# its server in a list. WARTUNE_SID (or wartune.sh --server) pins a server instead.
#
# Settings, as environment variables or KEY=value lines in ~/.config/wartune/config:
#   WARTUNE_SID       server id to always use (default: the server last played)
#   WARTUNE_USER      account name (otherwise keyring, otherwise asked)
#   WARTUNE_PASS      password (environment only, never read from the file)
#   WARTUNE_FP        Flash player (default ~/.local/opt/flashplayer/flashplayer)
#   WARTUNE_PORT      local relay port (default 8766)
#   WARTUNE_LOG       relay log file (default: none)
#   WARTUNE_NO_STORE  1 = never read or write the keyring
#   WARTUNE_KWALLET_ENTRY  Folder/Entry: read the account from an existing KWallet entry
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
      WARTUNE_SID|WARTUNE_USER|WARTUNE_FP|WARTUNE_PORT|WARTUNE_LOG|WARTUNE_NO_STORE|WARTUNE_LANG|WARTUNE_KWALLET_ENTRY)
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
  wartune.sh            start the game
  wartune.sh --server   choose the server to play on, in a list
  wartune.sh --forget   erase the account saved in the keyring
  wartune.sh --servers [words]   print the server list (advanced)
  wartune.sh --help

The first start asks for your account, then remembers it. The game opens on the server
you last played on; an account that has never played picks its server in a list.
Settings: environment variables or KEY=value lines in $CONF
  WARTUNE_SID, WARTUNE_USER, WARTUNE_PASS (environment only), WARTUNE_FP, WARTUNE_PORT,
  WARTUNE_LOG, WARTUNE_NO_STORE=1, WARTUNE_LANG=en|fr" \
    "Usage :
  wartune.sh            lance le jeu
  wartune.sh --server   choisir le serveur de jeu, dans une liste
  wartune.sh --forget   efface le compte enregistré dans le coffre-fort
  wartune.sh --servers [mots]   affiche la liste des serveurs (avancé)
  wartune.sh --help

Le premier lancement demande votre compte, puis s'en souvient. Le jeu s'ouvre sur le
dernier serveur joué ; un compte qui n'a jamais joué choisit son serveur dans une liste.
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
pick_list() {   # $1 = question, $2 = lines "id<TAB>label"; prints the chosen id
  local args=() id label i=0 a
  if have kdialog; then
    while IFS=$'\t' read -r id label; do args+=("$id" "$label"); done <<<"$2"
    kdialog --title Wartune --menu "$1" "${args[@]}"
  elif have zenity; then
    while IFS=$'\t' read -r id label; do args+=("$id" "$label"); done <<<"$2"
    zenity --list --title=Wartune --text="$1" --width=480 --height=420 \
      --column=id --column="$(m Server Serveur)" --hide-column=1 --print-column=1 "${args[@]}"
  elif [ -t 0 ]; then
    while IFS=$'\t' read -r id label; do i=$((i + 1)); args+=("$id"); printf '%3d) %s\n' "$i" "$label" >&2; done <<<"$2"
    read -r -p "$1 [1-$i]: " a
    [[ "$a" =~ ^[0-9]+$ ]] && [ "$a" -ge 1 ] && [ "$a" -le "$i" ] || return 1
    printf '%s\n' "${args[$((a - 1))]}"
  else no_input; return 3; fi
}

# --- Servers ------------------------------------------------------------------------------
servers() {   # $1 = words that must all appear in the id, name or platform; $2 = table|tsv
  curl -fsS -A "$UA" "https://wartune.wan.com/index/getServerListByGid?gid=$GID" \
  | python3 -I -c '
import json, sys
words = sys.argv[1].lower().split()
d = json.load(sys.stdin)
rows = []
for plat, lst in d["server"].items():
    for s in lst:
        rows.append((str(s.get("platform_name") or d["plat"].get(plat, plat)),
                     str(s["servername"]), str(s["sid"])))
tsv = sys.argv[2] == "tsv"   # the picker matches on names only, the table also on the id
rows = [r for r in sorted(rows)
        if all(w in ("%s %s %s" % ("" if tsv else r[2], r[0], r[1])).lower() for w in words)]
if tsv:
    for plat, name, sid in rows:
        print("%s\t%s  (%s)" % (sid, name, plat))
else:
    print("%6s  %-16s %s" % ("sid", sys.argv[3], sys.argv[4]))
    for plat, name, sid in rows:
        print("%6s  %-16s %s" % (sid, plat, name))
' "${1:-}" "${2:-table}" "$(m platform plateforme)" "$(m server serveur)"
}
conf_set() {   # $1 = key, $2 = value
  mkdir -p "$(dirname "$CONF")"; touch "$CONF"
  { grep -v "^$1=" "$CONF" || true; printf '%s=%s\n' "$1" "$2"; } > "$CONF.tmp"
  mv "$CONF.tmp" "$CONF"
}
choose_server() {   # asks which server, in a list; sets SID and remembers it
  local q="" hint="" list n
  while :; do
    q="$(prompt_text "${hint}$(m "Which server do you play on? Type part of its name (for example: S70, Temple, Kabam)." \
                                "Sur quel serveur jouez-vous ? Tapez une partie de son nom (par exemple : S70, Temple, Kabam).")" "$q")" || quit $?
    list="$(servers "$q" tsv)" || err "Could not get the server list from wartune.wan.com." \
                                      "Impossible d'obtenir la liste des serveurs depuis wartune.wan.com."
    n="$(grep -c . <<<"$list" || true)"
    if [ "$n" = 0 ]; then
      hint="$(m "No server matches \"$q\"." "Aucun serveur ne correspond à « $q ».")"$'\n'
    elif [ "$n" -gt 40 ]; then
      hint="$(m "$n servers match \"$q\": please be more specific." "$n serveurs correspondent à « $q » : précisez.")"$'\n'
    else
      break
    fi
  done
  if [ "$n" = 1 ]; then SID="${list%%$'\t'*}"
  else SID="$(pick_list "$(m "Choose your server" "Choisissez votre serveur")" "$list")" || quit $?; fi
  [[ "$SID" =~ ^[0-9]+$ ]] || err "No server chosen." "Aucun serveur choisi."
  conf_set WARTUNE_SID "$SID"
}
recent_sid() {   # server last played with this account, read from the sign-in answer in $R
  printf '%s' "$R" | python3 -I -c '
import json, re, sys
try:
    d = json.loads(re.search(r"\{.*\}", sys.stdin.read(), re.S).group(0))
    recent = (d.get("datas") or {}).get("recently") or []
    if isinstance(recent, dict):
        recent = [recent]
    for e in recent:
        if e and str(e.get("gid")) == sys.argv[1] and str(e.get("sid", "")).isdigit():
            print(e["sid"])
            break
except Exception:
    pass
' "$GID" 2>/dev/null || true
}

have curl || err "curl is required. Run ./install.sh." "curl est requis. Lancez ./install.sh."
have python3 || err "python3 is required. Run ./install.sh." "python3 est requis. Lancez ./install.sh."

case "${1:-}" in
  --servers)   servers "${2:-}" table; exit 0 ;;
  --server)    choose_server
               m "Server $SID saved in $CONF" "Serveur $SID enregistré dans $CONF"; exit 0 ;;
  -h|--help)   usage; exit 0 ;;
  ""|--forget) ;;
  *)           m "Unknown option: $1 (see --help)" "Option inconnue : $1 (voir --help)" >&2; exit 2 ;;
esac

# --- Keyring: KWallet ("Wartune" folder), else libsecret (secret-tool) ------------------
# With neither, nothing is saved: the account is asked on every start.
STORE=none
# qdbus for Qt 6 is "qdbus6" on Debian/Ubuntu/Arch, "qdbus-qt6" on Fedora/openSUSE
QDBUS=""
for q in qdbus6 qdbus-qt6 /usr/lib64/qt6/bin/qdbus /usr/lib/qt6/bin/qdbus; do
  if have "$q"; then QDBUS="$q"; break; fi
done
KW=("${QDBUS:-qdbus6}" org.kde.kwalletd6 /modules/kwalletd6 org.kde.KWallet)
KH=-1
# WARTUNE_KWALLET_ENTRY=Folder/Entry: use an existing KWallet entry instead of the
# "Wartune" folder. Its first line is the password; the account name is on a line
# "identifiant: ...", "login: ..." or "username: ...". The entry is only read, never changed.
KENTRY="${WARTUNE_KWALLET_ENTRY:-}"
if [ "${WARTUNE_NO_STORE:-0}" != 1 ]; then
  if [ -n "$QDBUS" ] && KH="$("${KW[@]}".open kdewallet 0 wartune 2>/dev/null)" \
     && [[ "$KH" =~ ^[0-9]+$ ]]; then
    STORE=kwallet
  elif have secret-tool; then
    STORE=libsecret
  fi
fi
entry_read() {   # $1 = user|pass, read from the KWallet entry $KENTRY
  local t
  t="$("${KW[@]}".readPassword "$KH" "${KENTRY%%/*}" "${KENTRY#*/}" wartune 2>/dev/null)" || return 0
  case "$1" in
    pass) printf '%s\n' "$t" | head -n 1 | tr -d '\r' ;;
    user) printf '%s\n' "$t" | grep -i -m 1 -E '^[[:space:]]*(identifiant|login|username|utilisateur|user)[[:space:]]*:' \
            | sed -E 's/^[^:]*:[[:space:]]*//; s/[[:space:]]*\r?$//' || true ;;
  esac
}
store_read() {
  if [ "$STORE" = kwallet ] && [ -n "$KENTRY" ]; then entry_read "$1"; return; fi
  case "$STORE" in
    kwallet)   "${KW[@]}".readPassword "$KH" Wartune "$1" wartune 2>/dev/null || true ;;
    libsecret) secret-tool lookup application wartune-launcher field "$1" 2>/dev/null || true ;;
  esac
}
store_write() {
  [ -z "$KENTRY" ] || [ "$STORE" != kwallet ] || return 0   # never touch the user's own entry
  case "$STORE" in
    kwallet)   "${KW[@]}".createFolder "$KH" Wartune wartune >/dev/null
               "${KW[@]}".writePassword "$KH" Wartune "$1" "$2" wartune >/dev/null ;;
    libsecret) printf '%s' "$2" | secret-tool store --label="Wartune ($1)" \
                 application wartune-launcher field "$1" ;;
  esac
}
store_forget() {
  if [ "$STORE" = kwallet ] && [ -n "$KENTRY" ]; then
    m "The account comes from the KWallet entry $KENTRY: remove WARTUNE_KWALLET_ENTRY from $CONF to stop using it (the entry itself is left alone)." \
      "Le compte vient de l'entrée KWallet $KENTRY : retirez WARTUNE_KWALLET_ENTRY de $CONF pour ne plus l'utiliser (l'entrée elle-même n'est pas touchée)."
    return
  fi
  case "$STORE" in
    kwallet)   for k in user pass; do
                 "${KW[@]}".removeEntry "$KH" Wartune "$k" wartune >/dev/null 2>&1 || true
               done ;;
    libsecret) secret-tool clear application wartune-launcher 2>/dev/null || true ;;
    none)      m "No keyring in use: nothing to erase." "Aucun coffre-fort utilisé : rien à effacer."; return ;;
  esac
  m "Account erased from the keyring ($STORE)." "Compte effacé du coffre-fort ($STORE)."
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
[ -z "$SID" ] || [[ "$SID" =~ ^[0-9]+$ ]] || err \
  "Invalid WARTUNE_SID: \"$SID\". Expected a number; run wartune.sh --server to choose a server." \
  "WARTUNE_SID invalide : « $SID ». Attendu : un nombre ; lancez wartune.sh --server pour choisir un serveur."

JAR="$(mktemp)"; RELAY=""
trap 'rm -f "$JAR" "$JAR.ready"; [ -z "$RELAY" ] || kill "$RELAY" 2>/dev/null || true' EXIT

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

# Server: the pinned one, else the one last played with this account, else asked once
[ -n "$SID" ] || SID="$(recent_sid)"
[ -n "$SID" ] || choose_server

G="$(curl -s -c "$JAR" -b "$JAR" -A "$UA" "https://wartune.wan.com/index/get_game_url/?sid=$SID" \
  | python3 -I -c 'import json,sys;print(json.load(sys.stdin)["data"] or "")' 2>/dev/null || true)"
[ -n "$G" ] || err "Could not get the game address for server $SID. Run wartune.sh --server to choose another one." \
                   "Impossible d'obtenir l'adresse du serveur $SID. Lancez wartune.sh --server pour en choisir un autre."
ORIGIN="$(echo "$G" | grep -oE '^https://[^/]+' || true)"
[ -n "$ORIGIN" ] || err "Unexpected game address for server $SID." "Adresse de jeu inattendue pour le serveur $SID."

# Local relay (restarted on every start, so it always follows the right game server)
pkill -f "wt-proxy.py .* $PORT " 2>/dev/null || true
for _ in $(seq 20); do pgrep -f "wt-proxy.py .* $PORT " >/dev/null || break; sleep 0.1; done
python3 -I "$DIR/wt-proxy.py" "$ORIGIN" "$PORT" "$LOG" "$JAR.ready" &
RELAY=$!
# The relay creates the .ready file once the port is its own. Never start the game without it:
# whatever else listens on that port would receive the session key.
for _ in $(seq 100); do
  [ ! -e "$JAR.ready" ] || break
  kill -0 "$RELAY" 2>/dev/null || break
  sleep 0.1
done
[ -e "$JAR.ready" ] || err "The local relay did not start. Is port $PORT already in use (set WARTUNE_PORT to a free one)? Can the log file be written ($LOG)?" \
                           "Le relais local n'a pas démarré. Le port $PORT est-il déjà pris (indiquez un port libre avec WARTUNE_PORT) ? Le journal est-il accessible en écriture ($LOG) ?"

# Browser mode: no desktopType=1 (that one is for the Windows client only)
URL="http://127.0.0.1:$PORT${G#"$ORIGIN"}"
URL="${URL/game.jsp/Loading.swf}&rnd=$(date +%s)"
"$FP" "$URL" || true

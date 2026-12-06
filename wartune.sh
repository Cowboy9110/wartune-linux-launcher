#!/usr/bin/env bash
# Wartune sur Linux : lecteur Flash autonome + relais local (sans Wine).
#  1) connexion à 7Road  2) adresse du jeu pour le serveur choisi
#  3) relais local (HTTP -> HTTPS, une seule origine pour Flash)  4) lecteur Flash
#
# Usage :
#   wartune.sh                     lance le jeu
#   wartune.sh --servers [filtre]  liste les serveurs et leur identifiant (sid)
#   wartune.sh --forget            efface les identifiants enregistrés dans le coffre-fort
#
# Réglages (variables d'environnement, ou lignes CLE=valeur dans ~/.config/wartune/config) :
#   WARTUNE_SID       identifiant du serveur (demandé au premier lancement, puis mémorisé)
#   WARTUNE_USER      identifiant du compte (sinon coffre-fort, sinon demandé)
#   WARTUNE_PASS      mot de passe (environnement uniquement, jamais lu dans le fichier)
#   WARTUNE_FP        lecteur Flash (~/.local/opt/flashplayer/flashplayer par défaut)
#   WARTUNE_PORT      port du relais local (8766 par défaut)
#   WARTUNE_LOG       journal du relais (aucun par défaut)
#   WARTUNE_NO_STORE  1 = ne rien lire ni écrire dans le coffre-fort
set -euo pipefail

DIR="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/wartune/config"
GID=25   # identifiant du jeu Wartune sur wartune.wan.com
UA='Mozilla/5.0 (Windows NT 6.1; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/69.0 Safari/537.36'

# Fichier de réglages : l'environnement garde la priorité, le mot de passe n'y est jamais lu.
if [ -f "$CONF" ]; then
  while IFS='=' read -r k v || [ -n "$k" ]; do
    v="${v%$'\r'}"
    case "$k" in
      WARTUNE_SID|WARTUNE_USER|WARTUNE_FP|WARTUNE_PORT|WARTUNE_LOG|WARTUNE_NO_STORE)
        [ -n "${!k:-}" ] || printf -v "$k" '%s' "$v" ;;
    esac
  done < "$CONF"
fi
FP="${WARTUNE_FP:-$HOME/.local/opt/flashplayer/flashplayer}"
SID="${WARTUNE_SID:-}"
PORT="${WARTUNE_PORT:-8766}"
LOG="${WARTUNE_LOG:-/dev/null}"

have() { command -v "$1" >/dev/null 2>&1; }
quit() { [ "$1" != 3 ] || exit 1; exit 0; }   # 3 = saisie impossible, sinon annulation par l'utilisateur

# --- Dialogues : kdialog, sinon zenity, sinon terminal -------------------------------
say_err() {
  if have kdialog; then kdialog --title Wartune --error "$1" 2>/dev/null || echo "$1" >&2
  elif have zenity; then zenity --error --title=Wartune --text="$1" 2>/dev/null || echo "$1" >&2
  else echo "$1" >&2; fi
}
err() { say_err "$1"; exit 1; }
prompt_text() {   # $1 = question, $2 = valeur proposée
  if have kdialog; then kdialog --title Wartune --inputbox "$1" "$2"
  elif have zenity; then zenity --entry --title=Wartune --text="$1" --entry-text="$2"
  elif [ -t 0 ]; then local a; read -r -p "$1 [$2] : " a; printf '%s\n' "${a:-$2}"
  else echo "Aucun moyen de saisie (kdialog, zenity ou terminal)." >&2; return 3; fi
}
prompt_secret() {   # $1 = question
  if have kdialog; then kdialog --title Wartune --password "$1"
  elif have zenity; then zenity --password --title="Wartune - $1"
  elif [ -t 0 ]; then local a; read -r -s -p "$1 : " a; echo >&2; printf '%s\n' "$a"
  else echo "Aucun moyen de saisie (kdialog, zenity ou terminal)." >&2; return 3; fi
}

servers() {   # $1 = filtre facultatif (numéro, nom ou plateforme)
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
print("%6s  %-16s %s" % ("sid", "plateforme", "serveur"))
for plat, name, sid in sorted(rows):
    if flt in ("%s %s %s" % (sid, plat, name)).lower():
        print("%6s  %-16s %s" % (sid, plat, name))
' "${1:-}"
}

have curl || err "curl est requis."
have python3 || err "python3 est requis."

case "${1:-}" in
  --servers)   servers "${2:-}"; exit 0 ;;
  -h|--help)   sed -n '2,18s/^# \{0,1\}//p' "${BASH_SOURCE[0]}"; exit 0 ;;
  ""|--forget) ;;
  *)           echo "Option inconnue : $1 (voir --help)" >&2; exit 2 ;;
esac

# --- Coffre-fort : KWallet (dossier "Wartune"), sinon libsecret (secret-tool) ----------
# Sans l'un ni l'autre, rien n'est enregistré : les identifiants sont demandés à chaque fois.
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
    none)      echo "Aucun coffre-fort utilisé : rien à effacer."; return ;;
  esac
  echo "Identifiants effacés du coffre-fort ($STORE)."
}

conf_set() {   # $1 = clé, $2 = valeur
  mkdir -p "$(dirname "$CONF")"; touch "$CONF"
  { grep -v "^$1=" "$CONF" || true; printf '%s=%s\n' "$1" "$2"; } > "$CONF.tmp"
  mv "$CONF.tmp" "$CONF"
}

[ "${1:-}" != --forget ] || { store_forget; exit 0; }

[ -x "$FP" ] || err "Lecteur Flash introuvable : $FP
Installez le lecteur Flash autonome (voir le README) ou indiquez son chemin avec WARTUNE_FP."

# Serveur : demandé une fois, puis mémorisé dans le fichier de réglages
if [ -z "$SID" ]; then
  SID="$(prompt_text "Identifiant du serveur (sid). Liste : wartune.sh --servers" "")" || quit $?
  [[ "$SID" =~ ^[0-9]+$ ]] || err "Identifiant de serveur invalide : « $SID ». Attendu : un nombre (voir wartune.sh --servers)."
  conf_set WARTUNE_SID "$SID"
fi
[[ "$SID" =~ ^[0-9]+$ ]] || err "WARTUNE_SID invalide : « $SID ». Attendu : un nombre (voir wartune.sh --servers)."

JAR="$(mktemp)"; RELAY=""
trap 'rm -f "$JAR"; [ -z "$RELAY" ] || kill "$RELAY" 2>/dev/null || true' EXIT

enc() { python3 -I -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1],safe=""))' "$1"; }
login() {
  R="$(curl -s -c "$JAR" -b "$JAR" -A "$UA" \
    "https://7.wan.com/accounts/checklogin.html?cn=$(enc "$USER_NAME")&pwd=$(enc "$PASS")&jsonpcallback=cb")"
  echo "$R" | grep -q '"state":"1"'
}
ask() {
  USER_NAME="$(prompt_text "${1:-}Identifiant du compte" "${USER_NAME:-}")" || quit $?
  PASS="$(prompt_secret "Mot de passe pour $USER_NAME")" || quit $?
}

# Identifiants : environnement, sinon coffre-fort, sinon saisie
USER_NAME="${WARTUNE_USER:-$(store_read user)}"; PASS="${WARTUNE_PASS:-$(store_read pass)}"
[ -n "$USER_NAME" ] && [ -n "$PASS" ] || ask
until login; do
  MSG="$(echo "$R" | grep -o '"msg":"[^"]*"' | cut -d'"' -f4 || true)"
  ask "Connexion refusée (${MSG:-erreur}).
"
done
store_write user "$USER_NAME" || true
store_write pass "$PASS" || true
unset PASS

G="$(curl -s -c "$JAR" -b "$JAR" -A "$UA" "https://wartune.wan.com/index/get_game_url/?sid=$SID" \
  | python3 -I -c 'import json,sys;print(json.load(sys.stdin)["data"] or "")' 2>/dev/null || true)"
[ -n "$G" ] || err "Impossible d'obtenir l'adresse du serveur $SID (voir wartune.sh --servers)."
ORIGIN="$(echo "$G" | grep -oE '^https://[^/]+' || true)"
[ -n "$ORIGIN" ] || err "Adresse de jeu inattendue pour le serveur $SID."

# Relais local (redémarré à chaque lancement, pour suivre le bon serveur de jeu)
pkill -f "wt-proxy.py .* $PORT " 2>/dev/null || true
python3 -I "$DIR/wt-proxy.py" "$ORIGIN" "$PORT" "$LOG" &
RELAY=$!
for _ in $(seq 20); do curl -s -o /dev/null "http://127.0.0.1:$PORT/crossdomain.xml" && break; sleep 0.2; done

# Mode navigateur : pas de desktopType=1 (réservé au client Windows)
URL="http://127.0.0.1:$PORT${G#"$ORIGIN"}"
URL="${URL/game.jsp/Loading.swf}&rnd=$(date +%s)"
"$FP" "$URL" || true

# Wartune sur Linux

Lanceur non officiel pour jouer à Wartune (version wan.com / 7Road) sur Linux, sans Wine :
le lecteur Flash autonome de Linux, plus un petit relais local.

Vous jouez avec **votre propre compte** : le dépôt ne contient aucun identifiant, et le
lanceur vous demande les vôtres au premier lancement.

## Ce qu'il fait

1. Il se connecte à votre compte sur `7.wan.com`.
2. Il demande à `wartune.wan.com` l'adresse de jeu du serveur que vous avez choisi.
3. Il démarre un relais sur `127.0.0.1` (`wt-proxy.py`) qui transmet les requêtes en HTTPS
   vers le serveur de jeu et les CDN `*.7road.net`.
4. Il ouvre le jeu dans le lecteur Flash autonome, en passant par ce relais.

Le relais est là parce que le lecteur Flash autonome reste bloqué quand il charge le jeu
directement en HTTPS. Il réécrit aussi les adresses `*.7road.net` pour que le jeu ne voie
qu'une seule origine, ce qui évite les erreurs de sécurité de Flash.

## Prérequis

- `bash`, `curl`, `python3` (bibliothèque standard uniquement).
- Le **lecteur Flash autonome pour Linux** (« projector », fichier
  `flash_player_sa_linux.x86_64.tar.gz`, version 32). C'est un logiciel propriétaire
  d'Adobe, qui ne le distribue plus : il n'est pas fourni ici, à vous de vous le procurer.
  Décompressez-le pour obtenir `~/.local/opt/flashplayer/flashplayer`, ou indiquez un autre
  chemin avec `WARTUNE_FP`. Il a besoin des bibliothèques GTK 2 de votre distribution.
- Pour les fenêtres de saisie : `kdialog` ou `zenity`. Sans eux, lancez le script depuis un
  terminal.
- Pour mémoriser les identifiants : KWallet (`qdbus6`) ou libsecret (`secret-tool`). Sans
  eux, ils sont redemandés à chaque lancement.

## Installation

```sh
git clone https://github.com/Cowboy9110/wartune-linux-launcher.git
cd wartune-linux-launcher
./install.sh
```

`install.sh` copie les deux scripts dans `~/.local/opt/wartune` et ajoute une entrée
« Wartune » au menu des applications. Aucun droit administrateur n'est nécessaire. Vous
pouvez aussi lancer `./wartune.sh` directement depuis le dossier cloné.

## Premier lancement

1. **Trouvez l'identifiant de votre serveur (`sid`).** Ce n'est pas le numéro affiché dans
   le nom du serveur. La commande suivante affiche la liste publique, filtrée par nom,
   plateforme ou numéro :

   ```sh
   ./wartune.sh --servers "Server 70"
   ```

2. **Lancez le jeu** (menu des applications, ou `./wartune.sh`). Le lanceur demande le `sid`,
   puis l'identifiant et le mot de passe de votre compte.

Le `sid` est mémorisé dans `~/.config/wartune/config`. L'identifiant et le mot de passe
sont enregistrés dans le coffre-fort du système (KWallet, dossier « Wartune », ou
libsecret), jamais dans un fichier en clair. Les lancements suivants ne posent plus de
question.

Pour changer de compte ou effacer ce qui est enregistré :

```sh
./wartune.sh --forget
```

## Réglages

Par variable d'environnement, ou par ligne `CLE=valeur` dans `~/.config/wartune/config`
(modèle : [`config.example`](config.example)). L'environnement a la priorité.

| Variable | Rôle | Par défaut |
|---|---|---|
| `WARTUNE_SID` | Identifiant du serveur | demandé au premier lancement |
| `WARTUNE_USER` | Identifiant du compte | coffre-fort, sinon demandé |
| `WARTUNE_PASS` | Mot de passe (environnement uniquement, jamais lu dans le fichier) | coffre-fort, sinon demandé |
| `WARTUNE_FP` | Chemin du lecteur Flash | `~/.local/opt/flashplayer/flashplayer` |
| `WARTUNE_PORT` | Port du relais local | `8766` |
| `WARTUNE_LOG` | Journal du relais | aucun |
| `WARTUNE_NO_STORE` | `1` : ne rien lire ni écrire dans le coffre-fort | `0` |

## Sécurité : ce qu'il faut savoir

- Le mot de passe est envoyé à `7.wan.com` en HTTPS, dans l'adresse de la requête : c'est
  le fonctionnement de la page de connexion du site.
- Pendant la connexion, le mot de passe passe brièvement en argument de `curl` et de
  `python3` (et de `qdbus6` avec KWallet). Un autre programme tournant sous votre session
  peut le voir à ce moment-là. Évitez les machines partagées.
- Le relais n'écoute que sur `127.0.0.1`. Entre le lecteur Flash et le relais, le trafic
  est en HTTP sur votre machine ; du relais vers Internet, il est en HTTPS avec
  vérification des certificats.
- Si vous activez `WARTUNE_LOG`, les paramètres `user`, `key`, `pwd` et `cn` sont masqués
  dans le journal.
- Le lecteur Flash n'est plus maintenu depuis fin 2020 et ne reçoit plus de correctifs.
  Ne l'utilisez que pour ce jeu.

## État

La première version a été écrite et utilisée en jeu sous Kubuntu 26.04 (Plasma 6, KWallet).
Cette version, rendue configurable, n'a pour l'instant été vérifiée que sur un banc d'essai
(faux services de connexion), y compris les solutions de repli (zenity, `secret-tool`,
saisie au terminal). Les retours sont bienvenus.

## Avertissement

Projet personnel, sans lien avec 7Road ni wan.com. Wartune et ses contenus appartiennent à
leurs propriétaires. Le lanceur ne modifie pas le jeu et ne contourne rien : il ouvre le
client du jeu avec votre compte, comme le ferait un navigateur. Son usage reste soumis aux
conditions d'utilisation du jeu, sous votre responsabilité.

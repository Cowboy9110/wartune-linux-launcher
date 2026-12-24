# Wartune sous Linux

[English](README.md) | **Français**

[![test](https://github.com/Cowboy9110/wartune-linux-launcher/actions/workflows/test.yml/badge.svg)](https://github.com/Cowboy9110/wartune-linux-launcher/actions/workflows/test.yml)

Lanceur non officiel pour jouer à Wartune (version wan.com / 7Road) sous Linux, sans Wine.
Ce dépôt suffit : l'installateur récupère le lecteur Flash et les bibliothèques dont il a
besoin, et le lanceur se connecte avec **votre propre compte**.

Le dépôt ne contient aucun compte, mot de passe ni serveur.

## Démarrage rapide

Copiez cette ligne dans un terminal et appuyez sur Entrée :

```sh
bash -c "$(curl -fsSL https://raw.githubusercontent.com/Cowboy9110/wartune-linux-launcher/main/install.sh)"
```

Elle télécharge le lanceur, installe tout ce dont le jeu a besoin, ajoute une icône
**Wartune** sur le bureau et dans le menu des applications, puis propose de lancer le jeu.
Ensuite, un clic sur l'icône suffit.

Vous pouvez aussi cloner le dépôt et lancer l'installateur depuis celui-ci :

```sh
git clone https://github.com/Cowboy9110/wartune-linux-launcher.git
cd wartune-linux-launcher
./install.sh
```

Lancez ensuite **Wartune** depuis l'icône du bureau ou le menu des applications (ou
`~/.local/opt/wartune/wartune.sh`). Le premier lancement demande l'identifiant et le mot
de passe de votre compte, et le jeu s'ouvre sur le dernier serveur sur lequel vous avez
joué. Ensuite il démarre sans rien demander.

Si votre compte n'a encore jamais joué, le lanceur demande quel serveur vous voulez :
tapez une partie de son nom et choisissez-le dans la liste.

La première fois, si une fenêtre « Stockage local » du lecteur Flash apparaît, cliquez sur
**Autoriser** : le jeu s'en sert pour mettre ses fichiers en cache.

## Ce que fait l'installateur

`./install.sh` ne demande aucun droit administrateur, sauf pour l'étape 3, et pose la
question avant d'utiliser `sudo`.

1. Il copie le lanceur dans `~/.local/opt/wartune` et ajoute une entrée « Wartune » au menu
   des applications et une icône sur le bureau.
2. Il télécharge le lecteur Flash autonome 32 d'Adobe pour Linux (8 Mo) dans
   `~/.local/opt/flashplayer`, depuis le serveur d'Adobe, ou depuis la copie de l'Internet
   Archive si celui d'Adobe est indisponible. Le fichier est comparé à une empreinte
   SHA-256 fixe avant toute installation.
3. Il vérifie que le lecteur Flash dispose de toutes ses bibliothèques (GTK 2, NSS, ALSA,
   libcurl, OpenGL) et installe celles qui manquent avec votre gestionnaire de paquets
   (`apt`, `dnf`, `zypper`, `pacman`).

Options : `--yes` (ne pas demander avant d'installer des paquets système), `--no-deps`
(seulement signaler ce qui manque), `--no-flash` (ne pas télécharger le lecteur Flash),
`--launch` (lancer le jeu à la fin sans demander), `--no-launch` (ne pas le proposer),
`--no-desktop-icon` (pas d'icône sur le bureau). Le relancer est sans risque : il ne fait
que ce qui manque encore.

## Testé sur

| Système | Ce qui est vérifié |
|---|---|
| Ubuntu 22.04, 24.04, 26.04 | Installation à neuf, à chaque modification (CI) |
| Debian 12, 13 | Installation à neuf, à chaque modification (CI) |
| Fedora (dernière version) | Installation à neuf, à chaque modification (CI) |
| openSUSE Tumbleweed | Installation à neuf, à chaque modification (CI) |
| Ubuntu 24.04 | Lanceur + relais + lecteur Flash exécutant le chargeur du jeu (CI) |
| Kubuntu 26.04 (Plasma 6, Wayland) | Joué en jeu avec la première version de ce lanceur |

« Installation à neuf » signifie : une image système nue, `./install.sh --yes`, puis la
vérification que le lecteur Flash trouve toutes ses bibliothèques et que la liste des
serveurs fonctionne. La CI ne se connecte jamais à un compte : la réponse de connexion est
simulée, donc l'étape de connexion elle-même et la détection du dernier serveur joué ne
sont couvertes que par l'usage réel.

Arch Linux : GTK 2 n'est plus dans les dépôts officiels. Installez `gtk2` depuis l'AUR,
puis lancez `./install.sh`. Ce cas n'est pas testé.

Le lecteur Flash n'existe que pour x86_64, et c'est un programme X11 : sous Wayland, il
passe par XWayland.

## Comment ça marche

1. Le lanceur se connecte à votre compte sur `7.wan.com`. La réponse liste les serveurs
   joués récemment avec ce compte : le lanceur prend le dernier serveur Wartune.
2. Il demande à `wartune.wan.com` l'adresse de jeu de ce serveur.
3. Il démarre un relais sur `127.0.0.1` (`wt-proxy.py`) qui transmet les requêtes en HTTPS
   vers le serveur de jeu et les CDN `*.7road.net`.
4. Il ouvre le jeu dans le lecteur Flash autonome, en passant par ce relais.

Le relais est là parce que le lecteur Flash autonome reste bloqué quand il charge le jeu
directement en HTTPS. Il réécrit aussi les adresses `*.7road.net` pour que le jeu ne voie
qu'une seule origine, ce qui évite les erreurs de sécurité de Flash.

## Votre compte

- Au premier lancement, le lanceur demande l'identifiant et le mot de passe de votre compte.
- Ils sont enregistrés dans le coffre-fort du système : KWallet (dossier « Wartune ») ou
  libsecret (`secret-tool`). Jamais dans un fichier en clair. Sans coffre-fort, ils sont
  redemandés à chaque fois.
- Votre compte est déjà dans KWallet ? Indiquez cette entrée au lanceur avec
  `WARTUNE_KWALLET_ENTRY=Dossier/Entrée` dans `~/.config/wartune/config` : sa première ligne
  est le mot de passe, et l'identifiant est sur une ligne `identifiant: ...` (ou `login:`,
  `username:`). Le lanceur lit seulement cette entrée, il ne la modifie jamais.
- Pour changer de compte ou effacer ce qui est enregistré : `wartune.sh --forget`.
- Pour jouer sur un autre serveur que le dernier joué : `wartune.sh --server` affiche la
  même liste et retient votre choix (dans `~/.config/wartune/config`).
- Les fenêtres de saisie utilisent `kdialog` ou `zenity`. Sans eux, lancez le lanceur
  depuis un terminal.

## Réglages

Par variable d'environnement, ou par ligne `CLE=valeur` dans `~/.config/wartune/config`
(modèle : [`config.example`](config.example)). L'environnement a la priorité.

| Variable | Rôle | Par défaut |
|---|---|---|
| `WARTUNE_SID` | Identifiant du serveur à toujours utiliser (posé par `wartune.sh --server`) | le dernier serveur joué |
| `WARTUNE_USER` | Identifiant du compte | coffre-fort, sinon demandé |
| `WARTUNE_PASS` | Mot de passe (environnement uniquement, jamais lu dans le fichier) | coffre-fort, sinon demandé |
| `WARTUNE_FP` | Chemin du lecteur Flash | `~/.local/opt/flashplayer/flashplayer` |
| `WARTUNE_PORT` | Port du relais local | `8766` |
| `WARTUNE_LOG` | Journal du relais | aucun |
| `WARTUNE_NO_STORE` | `1` : ne rien lire ni écrire dans le coffre-fort | `0` |
| `WARTUNE_KWALLET_ENTRY` | Entrée KWallet existante contenant le compte, sous la forme `Dossier/Entrée` | le dossier « Wartune » |
| `WARTUNE_LANG` | Langue des messages, `en` ou `fr` | langue du système |

## Sécurité : ce qu'il faut savoir

- Le mot de passe est envoyé à `7.wan.com` en HTTPS, dans l'adresse de la requête : c'est
  le fonctionnement de la page de connexion du site.
- Pendant la connexion, le mot de passe passe brièvement en argument de `curl` et de
  `python3` (et de `qdbus6` ou `qdbus-qt6` avec KWallet). Un autre programme tournant sous votre session
  peut le voir à ce moment-là. Évitez les machines partagées.
- Le relais n'écoute que sur `127.0.0.1`. Entre le lecteur Flash et le relais, le trafic
  est en HTTP sur votre machine ; du relais vers Internet, il est en HTTPS avec
  vérification des certificats.
- Si vous activez `WARTUNE_LOG`, les paramètres `user`, `key`, `pwd` et `cn` sont masqués
  dans le journal.
- Le lecteur Flash n'est plus maintenu depuis fin 2020 et ne reçoit plus de correctifs de
  sécurité. Ne l'utilisez que pour ce jeu.

## Désinstallation

```sh
~/.local/opt/wartune/wartune.sh --forget
rm -rf ~/.local/opt/wartune ~/.local/opt/flashplayer ~/.config/wartune
rm -f ~/.local/share/applications/wartune.desktop "$(xdg-user-dir DESKTOP)/wartune.desktop"
```

## Avertissement

Projet personnel, sans lien avec 7Road ni wan.com. Wartune et ses contenus appartiennent à
leurs propriétaires. Flash Player est un logiciel d'Adobe ; il est téléchargé à
l'installation et n'est pas redistribué ici. Le lanceur ne modifie pas le jeu et ne
contourne rien : il ouvre le client du jeu avec votre compte, comme le ferait un
navigateur. Son usage reste soumis aux conditions d'utilisation du jeu, sous votre
responsabilité.

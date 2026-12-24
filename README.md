# Wartune on Linux

**English** | [Français](README.fr.md)

[![test](https://github.com/Cowboy9110/wartune-linux-launcher/actions/workflows/test.yml/badge.svg)](https://github.com/Cowboy9110/wartune-linux-launcher/actions/workflows/test.yml)

Unofficial launcher to play Wartune (the wan.com / 7Road version) on Linux, without Wine.
This repository is all you need: the installer fetches the Flash player and the libraries
it depends on, and the launcher signs in with **your own account**.

No account, password or server is stored in this repository.

## Quick start

Copy this line into a terminal and press Enter:

```sh
bash -c "$(curl -fsSL https://raw.githubusercontent.com/Cowboy9110/wartune-linux-launcher/main/install.sh)"
```

It downloads the launcher, installs everything the game needs, puts a **Wartune** icon on
your desktop and in the applications menu, then offers to start the game. From then on, one
click on the icon is all it takes.

You can also clone the repository and run the installer from it:

```sh
git clone https://github.com/Cowboy9110/wartune-linux-launcher.git
cd wartune-linux-launcher
./install.sh
```

Then start **Wartune** from the desktop icon or the applications menu (or run
`~/.local/opt/wartune/wartune.sh`). The first start asks for your account name and
password, and the game opens on the server you last played on. After that it starts
without asking anything.

If your account has never played, the launcher asks which server you want: type part of
its name and pick it in the list.

The first time, if a "Local Storage" window from the Flash player appears, click
**Allow**: the game uses it to cache its files.

## What the installer does

`./install.sh` needs no administrator rights except for step 3, and asks before using
`sudo`.

1. Copies the launcher to `~/.local/opt/wartune` and adds a "Wartune" entry to the
   applications menu and an icon to the desktop.
2. Downloads Adobe's standalone Flash Player 32 for Linux (8 MB) into
   `~/.local/opt/flashplayer`, from Adobe's own server, or from the Internet Archive's
   copy if Adobe's is unavailable. The file is checked against a fixed SHA-256 before
   anything is installed.
3. Checks that the Flash player has every library it needs (GTK 2, NSS, ALSA, libcurl,
   OpenGL) and installs the missing ones with your package manager (`apt`, `dnf`,
   `zypper`, `pacman`).

Options: `--yes` (do not ask before installing system packages), `--no-deps` (only report
what is missing), `--no-flash` (do not download the Flash player), `--launch` (start the
game at the end without asking), `--no-launch` (do not offer it), `--no-desktop-icon` (no
icon on the desktop). Running it again is safe: it only does what is still missing.

## Tested on

| System | What is checked |
|---|---|
| Ubuntu 22.04, 24.04, 26.04 | Clean install, on every change (CI) |
| Debian 12, 13 | Clean install, on every change (CI) |
| Fedora (latest) | Clean install, on every change (CI) |
| openSUSE Tumbleweed | Clean install, on every change (CI) |
| Ubuntu 24.04 | Launcher + relay + Flash player running the game's loader (CI) |
| Kubuntu 26.04 (Plasma 6, Wayland) | Played in game with the first version of this launcher |

"Clean install" means: a bare system image, `./install.sh --yes`, then a check that the
Flash player finds all its libraries and that the server list works. The CI never signs in
to an account: the sign-in answer is simulated, so the sign-in step itself and the
detection of the last played server are only covered by real use.

Arch Linux: GTK 2 is no longer in the official repositories. Install `gtk2` from the AUR,
then run `./install.sh`. This path is not tested.

The Flash player only exists for x86_64, and is an X11 program: on Wayland it runs through
XWayland.

## How it works

1. The launcher signs in to your account on `7.wan.com`. The answer lists the servers the
   account played on recently: the launcher takes the latest Wartune one.
2. It asks `wartune.wan.com` for the game address of that server.
3. It starts a relay on `127.0.0.1` (`wt-proxy.py`) that forwards requests over HTTPS to
   the game server and to the `*.7road.net` CDNs.
4. It opens the game in the standalone Flash player, through that relay.

The relay exists because the standalone Flash player stalls when it loads the game
directly over HTTPS. It also rewrites `*.7road.net` addresses so the game sees a single
origin, which avoids Flash security errors.

## Your account

- On first start the launcher asks for your account name and password.
- They are saved in the system keyring: KWallet ("Wartune" folder) or libsecret
  (`secret-tool`). Never in a plain file. Without a keyring, they are asked every time.
- Already have the account in KWallet? Point the launcher at that entry with
  `WARTUNE_KWALLET_ENTRY=Folder/Entry` in `~/.config/wartune/config`: its first line is the
  password, and the account name is on a line `login: ...` (or `username:`,
  `identifiant:`). The launcher only reads that entry, it never changes it.
- To switch account or erase what is saved: `wartune.sh --forget`.
- To play on another server than the last one played: `wartune.sh --server` shows the
  same list and remembers your choice (in `~/.config/wartune/config`).
- Input windows use `kdialog` or `zenity`. Without them, start the launcher from a
  terminal.

## Settings

Environment variables, or `KEY=value` lines in `~/.config/wartune/config`
(template: [`config.example`](config.example)). The environment wins.

| Variable | Role | Default |
|---|---|---|
| `WARTUNE_SID` | Id of the server to always use (set by `wartune.sh --server`) | the server last played |
| `WARTUNE_USER` | Account name | keyring, else asked |
| `WARTUNE_PASS` | Password (environment only, never read from the file) | keyring, else asked |
| `WARTUNE_FP` | Path of the Flash player | `~/.local/opt/flashplayer/flashplayer` |
| `WARTUNE_PORT` | Local relay port | `8766` |
| `WARTUNE_LOG` | Relay log file | none |
| `WARTUNE_NO_STORE` | `1`: never read or write the keyring | `0` |
| `WARTUNE_KWALLET_ENTRY` | Existing KWallet entry holding the account, as `Folder/Entry` | the "Wartune" folder |
| `WARTUNE_LANG` | Message language, `en` or `fr` | system locale |

## Security: what you should know

- The password is sent to `7.wan.com` over HTTPS, in the address of the request: that is
  how the site's own sign-in page works.
- While signing in, the password briefly appears as an argument of `curl` and `python3`
  (and of `qdbus6` or `qdbus-qt6` with KWallet). Another program running in your session could see it at
  that moment. Avoid shared machines.
- The relay only listens on `127.0.0.1`. Traffic between the Flash player and the relay is
  plain HTTP on your machine; from the relay to the Internet it is HTTPS with certificate
  checking.
- With `WARTUNE_LOG` set, the `user`, `key`, `pwd` and `cn` parameters are masked in the
  log.
- The Flash player has not been maintained since the end of 2020 and gets no security
  fixes. Use it for this game only.

## Uninstall

```sh
~/.local/opt/wartune/wartune.sh --forget
rm -rf ~/.local/opt/wartune ~/.local/opt/flashplayer ~/.config/wartune
rm -f ~/.local/share/applications/wartune.desktop "$(xdg-user-dir DESKTOP)/wartune.desktop"
```

## Disclaimer

Personal project, not affiliated with 7Road or wan.com. Wartune and its content belong to
their owners. Flash Player is Adobe's software; it is downloaded at install time and not
redistributed here. The launcher does not modify the game and bypasses nothing: it opens
the game client with your account, the way a browser would. Using it remains subject to the
game's terms of service, under your own responsibility.

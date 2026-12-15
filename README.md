# claude-dev : poste de développement sur Unraid

Un seul exemplaire des sources et du travail en cours, accessible en SSH depuis n'importe quelle machine.

## 1. Mises à jour automatiques

L'image `ghcr.io/ludovicalchi/unraid-claude-dev:latest` est construite par GitHub Actions, testée (`tests/smoke.sh`), puis publiée :

| Quoi | Comment |
|---|---|
| PlatformIO, ESPHome, esptool, arduino-cli, GitHub CLI (`gh`), paquets Debian (dont Node.js) | reconstruction sans cache chaque lundi à 3 h UTC (dernières versions) |
| pico-sdk, KiCad (image `kicad/kicad`), actions GitHub | [Renovate](https://github.com/apps/renovate) ouvre une PR ; mineures et correctifs fusionnés seuls si la CI passe |
| Claude Code | installé dans le home, il se met à jour tout seul |
| Le conteneur sur Unraid | plugin **CA Auto Update Applications**, ou bouton *update* de l'onglet Docker |

Une mise à jour du conteneur le redémarre : les sessions tmux et un Claude Code en cours sont coupés (les fichiers, eux, ne bougent pas). Programmer l'auto-update la nuit, après la construction du lundi.

Construction locale, pour tester une modification : `docker build -t claude-dev:test .`

## 2. Installer le template

Dans un terminal Unraid :

```bash
wget -O /boot/config/plugins/dockerMan/templates-user/my-claude-dev.xml \
  https://raw.githubusercontent.com/ludovicalchi/unraid-claude-dev/main/my-claude-dev.xml
```

### Créer une clé SSH sur chaque PC

Une clé par PC (portable, fixe, bureau), dédiée à cet usage. Si `~/.ssh/id_ed25519.pub` existe déjà, passer directement à la copie. Dans PowerShell :

```powershell
ssh-keygen -t ed25519 -C "portable"     # le nom du PC, pour reconnaître la clé
```

- Entrée pour garder l'emplacement proposé (`C:\Users\<vous>\.ssh\id_ed25519`).
- **Passphrase** : sans passphrase, quiconque copie le fichier accède au conteneur ; recommandée sur un portable. Elle est demandée à chaque connexion, sauf si le service Windows `ssh-agent` est activé (droits administrateur) : `Set-Service ssh-agent -StartupType Automatic; Start-Service ssh-agent; ssh-add`.

Copier la clé publique dans le presse-papiers :

```powershell
Get-Content $env:USERPROFILE\.ssh\id_ed25519.pub | Set-Clipboard
```

### Créer le conteneur

Onglet **Docker → Add Container → Template : claude-dev**. Coller dans *Clés publiques SSH* la clé publique de chaque PC, séparées par `;`. Puis **Apply**. Le champ est relu à chaque démarrage : pour ajouter un PC plus tard, modifier le conteneur et y ajouter sa clé.

Performances : si `appdata` et `projets` sont sur le cache, préférer des chemins `/mnt/cache/...` (ou des partages « exclusive ») : les compilations sont nettement plus rapides qu'à travers `/mnt/user`.

## 3. Se connecter depuis chaque PC

Accès à distance : plugin **Tailscale** sur Unraid et sur chaque PC (aucun port à ouvrir sur la box).

À ajouter à la fin de `~/.ssh/config` (Windows : `C:\Users\<vous>\.ssh\config`), sans écraser ce qui s'y trouve déjà :

```
# Terminal : rattache toujours la même session tmux
Host dev
  HostName <nom-tailscale-unraid>
  Port 2222
  User dev
  RequestTTY yes
  RemoteCommand tmux new -A -s main

# VS Code Remote-SSH, scp
Host unraid-dev
  HostName <nom-tailscale-unraid>
  Port 2222
  User dev
```

`ssh dev` sur le portable, on ferme le capot, `ssh dev` sur le fixe : même session, Claude Code toujours en cours.

## 4. Premier démarrage (une fois)

```bash
claude                      # affiche une URL de connexion à ouvrir dans n'importe quel navigateur
git config --global user.name  "…"
git config --global user.email "…"
ssh-keygen -t ed25519       # puis ajouter ~/.ssh/id_ed25519.pub dans GitHub (Settings → SSH keys)
gh auth login               # GitHub CLI (PR, issues, CI) : GitHub.com, SSH, « Login with a web browser » (code à saisir sur n'importe quel PC)
```

Les projets sont dans `/workspace`.

## 5. Flasher depuis le PC où la carte est branchée


| Carte              | Compilation (conteneur)                                                                | Flash                                                                    |
| ------------------ | -------------------------------------------------------------------------------------- | ------------------------------------------------------------------------ |
| ESP32 (PlatformIO) | `pio run`                                                                              | port série partagé par le réseau, voir ci-dessous                        |
| Arduino            | `arduino-cli compile --output-dir build …`, ou projet PlatformIO `framework = arduino` | idem ESP32 si c'est un ESP ; sinon `.hex` + IDE/avrdude en local         |
| RP2040             | `cmake -B build -G Ninja && ninja -C build`                                            | `scp unraid-dev:/workspace/<projet>/build/<x>.uf2 E:\` (Pico en BOOTSEL) |
| PIC32              | `xc32-gcc` / `make`                                                                    | `scp` du `.hex`, puis MPLAB IPE en local                                 |
| ESPHome            | conteneur ESPHome officiel (`/config` = `/mnt/user/projets/esphome`)                   | 1ʳᵉ fois : navigateur (Web Serial, exige HTTPS) ; ensuite OTA            |


### ESP32 : flash et moniteur pilotés depuis le conteneur

Sur le PC local (une fois : `pip install esptool`) :

```powershell
esp_rfc2217_server -p 4000 COM5
```

Dans `platformio.ini` :

```ini
upload_port  = rfc2217://<nom-tailscale-du-pc>:4000?ign_set_control
monitor_port = rfc2217://<nom-tailscale-du-pc>:4000?ign_set_control
```

Autoriser le port 4000 entrant dans le pare-feu Windows, depuis Tailscale uniquement. Ne marche pas sur le port USB natif (USB-Serial-JTAG) des ESP32-S3/C3 : utiliser le port UART (CP210x/CH340).

### PIC32 : installer XC32 (une fois)

Microchip ne permet pas de le redistribuer dans une image publique : il s'installe dans le volume `/opt/microchip`, qui survit aux mises à jour. Récupérer le lien de l'installeur Linux sur le site Microchip, puis dans le conteneur :

```bash
wget -O /tmp/xc32.run '<lien de l’installeur>' && chmod +x /tmp/xc32.run
sudo /tmp/xc32.run --mode unattended --unattendedmodeui none \
  --netservername localhost --LicenseType FreeMode --prefix /opt/microchip/xc32
```

`xc32-gcc` est dans le `PATH` à la connexion suivante.

### RP2040 : débogage

Sur le PC local, avec la Debug Probe : `openocd -f interface/cmsis-dap.cfg -f target/rp2040.cfg -c "bind_to_address 0.0.0.0"`.
Dans le conteneur : `gdb-multiarch build/<x>.elf -ex "target extended-remote <nom-tailscale-du-pc>:3333"`.

## KiCad (sans interface graphique)

`kicad-cli` et le module Python `pcbnew` (KiCad 10, avec le `python3` du système) pour les scripts de génération et de fabrication : ERC, DRC, netlist, Gerber, PDF, rendus.

- Binaires repris de l'image officielle `kicad/kicad`, compilée pour la même Debian (trixie) ; la version suit le tag de cette image (Renovate). Si une future version change de base Debian, le test de l'image échoue et rien n'est publié.
- Bibliothèques officielles de symboles et d'empreintes dans `/usr/share/kicad/symbols` et `/usr/share/kicad/footprints`. Les tables de bibliothèques sont copiées dans `~/.config/kicad/<version>/` au démarrage si elles n'y sont pas.
- Pas de modèles 3D ni de démos (trop lourds) : `kicad-cli pcb render` fonctionne, mais sans les composants en relief.
- Les scripts qui supposent un chemin Windows (`%LOCALAPPDATA%\Programs\KiCad\…`) doivent lire le chemin d'une variable ou de `/usr/share/kicad`.

## Sécurité

- SSH par clé uniquement, utilisateur `dev` seul autorisé.
- `dev` a `sudo` sans mot de passe **dans le conteneur** (pour `apt install`). Le conteneur n'est pas privilégié et n'a pas accès au socket Docker.
- Sauvegarder `/mnt/user/appdata/claude-dev/home` (config Claude, clés SSH) et `/mnt/user/projets`.

 
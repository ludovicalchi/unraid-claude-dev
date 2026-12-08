#!/bin/bash
set -euo pipefail

HOME_DIR=/home/dev
KEY=/etc/ssh/hostkeys/ssh_host_ed25519_key

# Clé d'hôte persistante : pas d'alerte « host key changed » après une reconstruction de l'image
[ -f "$KEY" ] || ssh-keygen -q -N '' -t ed25519 -f "$KEY"

[ -n "${TZ:-}" ] && [ -f "/usr/share/zoneinfo/$TZ" ] && ln -sf "/usr/share/zoneinfo/$TZ" /etc/localtime

# Docker crée le dossier du volume en root : on ne rend que le haut à dev (pas de chown -R, ~/.platformio est lourd)
chown dev:users "$HOME_DIR"
sudo -u dev cp -r --update=none /etc/skel/. "$HOME_DIR/"

# Clés publiques autorisées : la variable du template fait foi, plusieurs clés séparées par « ; »
sudo -u dev mkdir -p "$HOME_DIR/.ssh"
chmod 700 "$HOME_DIR/.ssh"
if [ -n "${SSH_AUTHORIZED_KEYS:-}" ]; then
  printf '%s\n' "$SSH_AUTHORIZED_KEYS" | tr ';' '\n' | sed 's/^ *//' > "$HOME_DIR/.ssh/authorized_keys"
  chown dev:users "$HOME_DIR/.ssh/authorized_keys"
  chmod 600 "$HOME_DIR/.ssh/authorized_keys"
else
  echo "ATTENTION : SSH_AUTHORIZED_KEYS est vide, aucune connexion SSH ne sera possible." >&2
fi

# Claude Code s'installe dans le home persistant : il garde ses mises à jour automatiques entre deux reconstructions
if [ ! -x "$HOME_DIR/.local/bin/claude" ]; then
  sudo -u dev -H bash -c 'curl -fsSL https://claude.ai/install.sh | bash' \
    || echo "ATTENTION : installation de Claude Code échouée, elle sera retentée au prochain démarrage." >&2
fi

mkdir -p /run/sshd
exec /usr/sbin/sshd -D -e

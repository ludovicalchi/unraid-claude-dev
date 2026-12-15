# KiCad (kicad-cli, module Python pcbnew, bibliothèques officielles) : binaires de l'image officielle,
# compilés pour Debian trixie comme cette image. Version suivie par Renovate (tag de l'image).
FROM kicad/kicad:10.0.9 AS kicad

FROM debian:trixie-slim

# 99:100 = nobody:users d'Unraid : les fichiers créés sur /mnt/user gardent les bons droits
ARG DEV_UID=99
ARG DEV_GID=100
# renovate: datasource=github-tags depName=raspberrypi/pico-sdk
ARG PICO_SDK_VERSION=2.3.1

ENV LANG=C.UTF-8 \
    DEBIAN_FRONTEND=noninteractive \
    PIPX_HOME=/opt/pipx \
    PIPX_BIN_DIR=/usr/local/bin

# nodejs : exécute les hooks des plugins Claude Code écrits en JavaScript (ponytail…) ; Claude Code n'en a pas besoin
RUN apt-get update && apt-get install -y --no-install-recommends \
      openssh-server sudo tmux git curl wget ca-certificates less nano tzdata \
      ripgrep jq unzip xz-utils file procps iputils-ping usbutils \
      python3 python3-venv python3-pip pipx \
      nodejs \
      build-essential cmake ninja-build pkg-config libusb-1.0-0-dev \
      gcc-arm-none-eabi libnewlib-arm-none-eabi libstdc++-arm-none-eabi-newlib gdb-multiarch \
 && rm -rf /var/lib/apt/lists/*

# GitHub CLI (gh) : dépôt officiel (Debian n'a qu'une version ancienne), à jour à chaque reconstruction.
# L'authentification (gh auth login) est rangée dans ~/.config/gh, dans le home persistant
RUN curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg \
      -o /usr/share/keyrings/githubcli-archive-keyring.gpg \
 && chmod 644 /usr/share/keyrings/githubcli-archive-keyring.gpg \
 && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" \
      > /etc/apt/sources.list.d/github-cli.list \
 && apt-get update && apt-get install -y --no-install-recommends gh \
 && rm -rf /var/lib/apt/lists/*
# KiCad : dépendances d'exécution de kicad-cli et pcbnew (celles de l'image kicad/kicad, sans l'interface
# graphique Python, ngspice ni les démos ; libwxgtk-gl y arrivait par python3-wxgtk4.0)
RUN apt-get update && apt-get install -y --no-install-recommends \
      libpython3.13 python3-yaml python3-typing-extensions \
      libbz2-1.0 libcairo2 libglu1-mesa libglew2.2 libx11-6 \
      libwxgtk3.2-1t64 libwxgtk-gl3.2-1t64 libwxgtk-webview3.2-1t64 \
      libcurl4t64 libngspice0 libodbc2 zlib1g libgit2-1.9 libsecret-1-0 \
      libprotobuf32t64 libzstd1 libnng1 libspnav0 libpoppler-glib8t64 \
      libocct-foundation-7.8 libocct-modeling-data-7.8 libocct-modeling-algorithms-7.8 \
      libocct-data-exchange-7.8 libocct-visualization-7.8 libocct-ocaf-7.8 \
 && rm -rf /var/lib/apt/lists/*
COPY --from=kicad /usr/bin/kicad-cli /usr/bin/_*.kiface /usr/bin/
COPY --from=kicad /usr/lib/x86_64-linux-gnu/libki*.so.* /usr/lib/x86_64-linux-gnu/
COPY --from=kicad /usr/lib/x86_64-linux-gnu/kicad /usr/lib/x86_64-linux-gnu/kicad
COPY --from=kicad /usr/lib/python3/dist-packages/pcbnew.py /usr/lib/python3/dist-packages/
COPY --from=kicad /usr/share/kicad/symbols /usr/share/kicad/symbols
COPY --from=kicad /usr/share/kicad/footprints /usr/share/kicad/footprints
COPY --from=kicad /usr/share/kicad/template /usr/share/kicad/template
COPY --from=kicad /usr/share/kicad/resources /usr/share/kicad/resources
COPY --from=kicad /usr/share/kicad/schemas /usr/share/kicad/schemas
COPY --from=kicad /usr/share/kicad/scripting /usr/share/kicad/scripting
COPY --from=kicad /usr/share/kicad/plugins /usr/share/kicad/plugins
# Tables de bibliothèques par défaut, copiées dans le home de dev au démarrage si absentes (/etc/skel) :
# sans elles, l'ERC signale chaque symbole (« lib_symbol_issues »)
RUN ln -s ../../../bin/_pcbnew.kiface /usr/lib/python3/dist-packages/_pcbnew.so \
 && ldconfig \
 && cfg=/etc/skel/.config/kicad/$(kicad-cli version | cut -d. -f1,2) \
 && mkdir -p "$cfg" && cp /usr/share/kicad/template/*-lib-table "$cfg/"


# ESP32 / ESPHome : outils en venvs isolés ; leurs téléchargements (toolchains) vont dans le home persistant
RUN pipx install platformio && pipx install esptool && pipx install esphome

# Arduino : les cores téléchargés vont dans ~/.arduino15 (persistant)
RUN curl -fsSL https://raw.githubusercontent.com/arduino/arduino-cli/master/install.sh | BINDIR=/usr/local/bin sh

# RP2040
# shortcut: picotool n'est pas installé, le SDK le télécharge et le compile au premier build de chaque projet ; l'installer ici si ça devient lent
RUN git clone --depth 1 -b ${PICO_SDK_VERSION} --recurse-submodules --shallow-submodules \
      https://github.com/raspberrypi/pico-sdk.git /opt/pico-sdk

# Les variables ENV de Docker n'atteignent pas les sessions SSH : on passe par /etc/profile.d
# XC32 (PIC32) n'est pas redistribuable dans une image publique : il s'installe à la main dans le volume /opt/microchip
RUN printf '%s\n' \
      'export PICO_SDK_PATH=/opt/pico-sdk' \
      '[ -d /opt/microchip/xc32/bin ] && PATH="/opt/microchip/xc32/bin:$PATH"' \
      > /etc/profile.d/devtools.sh

# Locale des sessions SSH : pam_env lit ce fichier, y compris pour « RemoteCommand tmux » (shell non interactif)
RUN echo 'LANG=C.UTF-8' > /etc/default/locale

# Utilisateur dev : « * » = pas de mot de passe mais compte non verrouillé (sinon sshd refuse la clé)
RUN useradd -m -u ${DEV_UID} -g ${DEV_GID} -G dialout,plugdev -s /bin/bash dev \
 && usermod -p '*' dev \
 && echo 'dev ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/dev

# SSH : clé uniquement, utilisateur dev seulement, clé d'hôte dans un volume
RUN rm -f /etc/ssh/ssh_host_* && mkdir -p /run/sshd /etc/ssh/hostkeys \
 && printf '%s\n' \
      'PasswordAuthentication no' \
      'KbdInteractiveAuthentication no' \
      'PermitRootLogin no' \
      'AllowUsers dev' \
      'HostKey /etc/ssh/hostkeys/ssh_host_ed25519_key' \
      > /etc/ssh/sshd_config.d/claude-dev.conf

COPY entrypoint.sh /entrypoint.sh
# Fichier copié depuis Windows : retire les CRLF et rend exécutable
RUN sed -i 's/\r$//' /entrypoint.sh && chmod 755 /entrypoint.sh

VOLUME ["/home/dev", "/workspace", "/etc/ssh/hostkeys", "/opt/microchip"]
EXPOSE 22
ENTRYPOINT ["/entrypoint.sh"]

FROM python:3.14-slim-bookworm

ARG USERNAME=vscode

RUN apt-get update \
    && apt-get install -y --no-install-recommends bash ca-certificates curl git jq zip unzip nodejs npm ripgrep \
    && rm -rf /var/lib/apt/lists/*

RUN useradd -ms /bin/bash ${USERNAME}

RUN curl -LsSf https://astral.sh/uv/install.sh | sh \
    && install -m 0755 /root/.local/bin/uv /usr/local/bin/uv \
    && install -m 0755 /root/.local/bin/uvx /usr/local/bin/uvx

RUN npm install -g @openai/codex

RUN curl -sSL https://storage.yandexcloud.net/yandexcloud-yc/install.sh | bash -s -- -i /opt/yc -n \
    && ln -sf /opt/yc/bin/yc /usr/local/bin/yc

RUN mkdir -p /home/${USERNAME}/.config/yandex-cloud /home/${USERNAME}/.codex \
    && chown -R ${USERNAME}:${USERNAME} /home/${USERNAME}/.config /home/${USERNAME}/.codex

WORKDIR /workspaces/app

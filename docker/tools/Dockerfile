# syntax=docker/dockerfile:1
#
# yabomish/tools — offline chart / pandoc / mermaid toolbox (issue #109).
# See README.md for build, hardening flags and how to pin the base image digest.
# No agent/model credentials are baked into this image.

ARG BASE_IMAGE=node:22-bookworm-slim@sha256:c88745c2d38bc82ba20d2bdfdb18423b1d2b8968dbcfc6dbae140044ed14b31e
FROM ${BASE_IMAGE}

ARG UID=10001
ARG GID=10001
ARG MERMAID_CLI_VERSION=12.2.0
ARG PUPPETEER_VERSION=25.9.0

LABEL org.opencontainers.image.title="yabomish/tools" \
      org.opencontainers.image.description="Non-root offline toolbox: matplotlib chart.py, pandoc, mermaid-cli" \
      org.opencontainers.image.source="https://github.com/FakeRocket543/yabomish"

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1 \
    HOME=/tmp \
    MPLCONFIGDIR=/tmp/matplotlib \
    XDG_CACHE_HOME=/tmp/.cache \
    XDG_CONFIG_HOME=/tmp/.config \
    PUPPETEER_SKIP_DOWNLOAD=true \
    PUPPETEER_EXECUTABLE_PATH=/usr/bin/chromium \
    PATH=/opt/venv/bin:$PATH

# Runtime needs Python 3.11 (matplotlib 3.11 requires >=3.11), pandoc,
# chromium plus CJK/Latin fonts for mermaid-cli and Traditional Chinese charts.
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates \
      chromium \
      fonts-dejavu-core \
      fonts-noto-cjk \
      pandoc \
      python3 \
      python3-venv \
 && rm -rf /var/lib/apt/lists/*

# mermaid-cli 12 requires Node >=22.13 and puppeteer ^25; skip the browser
# download and use the Debian chromium binary instead.
RUN npm install --global --no-audit --no-fund \
      "@mermaid-js/mermaid-cli@${MERMAID_CLI_VERSION}" \
      "puppeteer@${PUPPETEER_VERSION}" \
 && npm cache clean --force

COPY requirements.txt /opt/tools/requirements.txt
COPY chart.py /opt/tools/chart.py
COPY mermaid-puppeteer.json /etc/mermaid-puppeteer.json

RUN python3 -m venv /opt/venv \
 && /opt/venv/bin/pip install --no-cache-dir -r /opt/tools/requirements.txt

# Dedicated non-root user. 10001 avoids the UID/GID 1000 `node` user that
# official node images already ship. At runtime `--user $(id -u):$(id -g)`
# may be passed to match the host owner of the mounted vault.
RUN groupadd --gid "${GID}" tools \
 && useradd --uid "${UID}" --gid tools --no-create-home --home-dir /tmp --shell /usr/sbin/nologin tools \
 && mkdir -p /vault/attachments \
     /tmp/matplotlib /tmp/.cache /tmp/.config \
 && chown -R "${UID}:${GID}" /vault /tmp/matplotlib /tmp/.cache /tmp/.config \
 && chmod 0555 /opt/tools/chart.py \
 && chmod 0444 /opt/tools/requirements.txt /etc/mermaid-puppeteer.json

WORKDIR /opt/tools
USER ${UID}:${GID}

CMD ["python", "chart.py", "--help"]

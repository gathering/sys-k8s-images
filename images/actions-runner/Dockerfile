# GitHub's runner for our own runners, sys-arc, with tools that workflows
# expect because GitHub's hosted runners have them. The official image has
# little more than git, curl and Docker.
FROM ghcr.io/actions/actions-runner:2.339.1@sha256:c42d2486c3e48af611257202bf1616cceaa916d5b56d5a1c84a5a138d206e84f

USER 0

# Ubuntu's packages are not pinned: an old version is removed from its
# archive when a new one comes, and the build would fail.
# hadolint ignore=DL3008
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        build-essential \
        gh \
        openssh-client \
        pipx \
        python3-pip \
        python3-venv \
        rsync \
        shellcheck \
        wget \
        xz-utils \
        zip \
        zstd \
    && rm -rf /var/lib/apt/lists/*

# Scripts may name /usr/local/bin/node.
COPY --from=node:26.15.1-bookworm-slim@sha256:91800df00693b328158b9ed5ed77eb28d63afdba500fed37789eed57dc17e214 \
    /usr/local/bin/node /usr/local/bin/
COPY --from=node:26.15.1-bookworm-slim@sha256:91800df00693b328158b9ed5ed77eb28d63afdba500fed37789eed57dc17e214 \
    /usr/local/lib/node_modules /usr/local/lib/node_modules
RUN ln -s ../lib/node_modules/npm/bin/npm-cli.js /usr/local/bin/npm \
    && ln -s ../lib/node_modules/npm/bin/npx-cli.js /usr/local/bin/npx

COPY --from=golang:1.27.5-bookworm@sha256:d545147393d9f53226bb60624f0f53a6173493c9d3eb456ec800e15b9152036e \
    /usr/local/go /usr/local/go
RUN ln -s /usr/local/go/bin/go /usr/local/go/bin/gofmt /usr/local/bin/

COPY --from=mikefarah/yq:4.55.1@sha256:fa87b3ad7c976c0bed64906caf15d7038da29b47d70259a613aa7694de6dc71b \
    /usr/bin/yq /usr/local/bin/
COPY --from=docker/compose-bin:v5.8.1@sha256:37ba7d58d1177e10aa5a1bd0053aab6b8c4e09f20f24f5f27b5684bd430164cb \
    /docker-compose /usr/local/lib/docker/cli-plugins/

# The official image's user, by name: its sudo rule and home belong to it.
# hadolint ignore=DL3066
USER runner

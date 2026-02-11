# syntax=docker/dockerfile:1.7
FROM python:3.11.8-slim-bookworm AS builder

ARG TORCH_WHL_INDEX=https://download.pytorch.org/whl/cpu

ENV PIP_DISABLE_PIP_VERSION_CHECK=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_NO_COMPILE=1

RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    set -eux; \
    apt-get -o Acquire::Retries=3 update; \
    apt-get install -y --no-install-recommends \
      build-essential \
      python3-dev

WORKDIR /tmp
COPY requirements.txt /tmp/requirements.txt

RUN --mount=type=cache,target=/root/.cache/pip,sharing=locked \
    set -eux; \
    TORCH_VERSION="$(awk -F'==' '$1=="torch" {print $2}' /tmp/requirements.txt)"; \
    test -n "${TORCH_VERSION}"; \
    grep -Ev '^torch==' /tmp/requirements.txt > /tmp/requirements.no-torch.txt; \
    pip install \
      --no-compile \
      --prefix=/install \
      --index-url "${TORCH_WHL_INDEX}" \
      --extra-index-url https://pypi.org/simple \
      "torch==${TORCH_VERSION}"; \
    pip install --no-compile --prefix=/install -r /tmp/requirements.no-torch.txt

FROM python:3.11.8-slim-bookworm

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    RAY_USAGE_STATS_ENABLED=0 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
    --mount=type=cache,target=/var/lib/apt/lists,sharing=locked \
    set -eux; \
    apt-get -o Acquire::Retries=3 update; \
    apt-get install -y --no-install-recommends \
      ca-certificates \
      tini; \
    useradd --create-home --shell /bin/bash app

COPY --from=builder /install /usr/local

WORKDIR /workspace
COPY --chown=app:app datafiner /workspace/datafiner
COPY --chown=app:app configs /workspace/configs
COPY --chown=app:app example /workspace/example
COPY --chown=app:app script /workspace/script
COPY --chown=app:app main.py /workspace/main.py
COPY --chown=app:app requirements.txt /workspace/requirements.txt

RUN install -m 0755 -o app -g app /workspace/script/ray_entrypoint.sh /opt/entrypoint.sh

USER app

ENTRYPOINT ["/usr/bin/tini", "--", "/opt/entrypoint.sh"]
CMD ["bash", "-lc", "if [ -n \"$PIPELINE_CONFIG\" ]; then bash script/run_local.sh main.py \"$PIPELINE_CONFIG\"; else echo 'Usage: docker compose run --rm -e PIPELINE_CONFIG=example/read_write.yaml app'; fi"]

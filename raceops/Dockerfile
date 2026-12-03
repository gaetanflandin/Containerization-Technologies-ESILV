FROM python:3.12-slim@sha256:44ff437bba879d4941b710a369a8f19266aea34b29002807f0c487fabc9eec9b AS base

FROM base AS builder
WORKDIR /build
COPY requirements.txt ./
RUN python -m pip install --disable-pip-version-check --no-cache-dir --prefix=/install -r requirements.txt

FROM base AS runtime
ARG RACEOPS_VERSION=0.1.0-dev
ARG RACEOPS_GIT_SHA=""
LABEL org.opencontainers.image.version="${RACEOPS_VERSION}" \
      org.opencontainers.image.revision="${RACEOPS_GIT_SHA}"

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app
COPY --from=builder /install/ /usr/local/
COPY app.py schema.sql ./
RUN groupadd --gid 10001 raceops \
    && useradd --uid 10001 --gid 10001 --no-create-home raceops
RUN python - <<'PY'
import json
import os
import re
from pathlib import Path

version = os.environ["RACEOPS_VERSION"]
revision = os.environ["RACEOPS_GIT_SHA"]
if revision and not re.fullmatch(r"[a-f0-9]{40}", revision):
    raise SystemExit("RACEOPS_GIT_SHA must be empty or a full lowercase Git SHA")
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.+-]+)?", version):
    raise SystemExit("RACEOPS_VERSION must be a version string")
metadata = {"version": version, "git_sha": revision or None}
Path("build-info.json").write_text(json.dumps(metadata) + "\n", encoding="utf-8")
PY

USER 10001:10001
EXPOSE 8000

CMD ["gunicorn", "--bind", "0.0.0.0:8000", "--workers", "2", "--access-logfile", "-", "app:create_app()"]

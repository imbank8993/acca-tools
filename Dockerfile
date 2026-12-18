# ACCA TOOLS — image produksi (Flask + gunicorn).
# Dibangun oleh GitHub Actions lalu disimpan di GHCR; VPS hanya `docker compose pull`.
#
# Isi image: LibreOffice, FFmpeg, Tesseract (+bahasa), ZBar, OpenCV libs, font,
# paket Python core + prod + optional (PyTorch versi CPU), dan Chromium Playwright.

# ─── Tahap 1: virtualenv Python (butuh compiler untuk beberapa paket) ────────
FROM python:3.11-slim-bookworm AS builder

ENV PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

RUN apt-get update \
    && apt-get install -y --no-install-recommends build-essential git \
    && rm -rf /var/lib/apt/lists/*

RUN python -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

COPY requirements-core.txt requirements-prod.txt requirements-optional.txt /tmp/req/

RUN pip install --upgrade pip setuptools wheel \
    && pip install -r /tmp/req/requirements-core.txt -r /tmp/req/requirements-prod.txt

# PyTorch versi CPU lebih dulu, supaya whisper/pix2tex/rembg tidak menarik versi CUDA (GB-an).
RUN pip install torch torchvision --index-url https://download.pytorch.org/whl/cpu

# Paket opsional dipasang satu per satu (best-effort): satu paket gagal tidak
# menggagalkan build; fiturnya saja yang nonaktif (cek di /capabilities).
RUN set -eu; \
    grep -vE '^\s*(#|$)' /tmp/req/requirements-optional.txt | while read -r pkg; do \
      pip install "$pkg" || echo "PERINGATAN: paket opsional gagal dipasang: $pkg"; \
    done

# ─── Tahap 2: runtime ────────────────────────────────────────────────────────
FROM python:3.11-slim-bookworm AS runtime

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PATH="/opt/venv/bin:$PATH" \
    PLAYWRIGHT_BROWSERS_PATH=/ms-playwright \
    HOME=/home/app \
    XDG_CACHE_HOME=/home/app/.cache \
    U2NET_HOME=/home/app/.cache/u2net \
    TZ=Asia/Makassar

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        libreoffice-core libreoffice-writer libreoffice-calc libreoffice-impress \
        ffmpeg \
        tesseract-ocr \
        tesseract-ocr-eng tesseract-ocr-ind tesseract-ocr-ara tesseract-ocr-fra \
        tesseract-ocr-deu tesseract-ocr-spa tesseract-ocr-ita tesseract-ocr-por \
        tesseract-ocr-rus tesseract-ocr-chi-sim tesseract-ocr-chi-tra \
        tesseract-ocr-jpn tesseract-ocr-kor tesseract-ocr-hin \
        imagemagick ghostscript poppler-utils \
        libzbar0 libgl1 libglib2.0-0 \
        libatomic1 \
        fonts-dejavu fonts-liberation fonts-noto-core fonts-noto-color-emoji \
        tzdata ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# User non-root. venv dimiliki app karena pix2tex mengunduh checkpoint ke folder paketnya.
RUN groupadd --system --gid 1001 app \
    && useradd --system --uid 1001 --gid app --home-dir /home/app --create-home app \
    && mkdir -p /home/app/.cache /ms-playwright \
    && chown -R app:app /home/app /ms-playwright

COPY --from=builder --chown=app:app /opt/venv /opt/venv

# Chromium untuk ACCA Plus › HTML ke Video (+ library sistemnya).
RUN if python -c "import playwright" 2>/dev/null; then \
      python -m playwright install --with-deps chromium \
      && chown -R app:app /ms-playwright \
      && rm -rf /var/lib/apt/lists/*; \
    else echo "playwright tidak terpasang, lewati Chromium"; fi

WORKDIR /app
COPY --chown=app:app app.py gunicorn.conf.py ./
COPY --chown=app:app routes ./routes
COPY --chown=app:app utils ./utils
COPY --chown=app:app templates ./templates
COPY --chown=app:app static ./static
COPY --chown=app:app scripts ./scripts

USER app

EXPOSE 3004

HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
  CMD python -c "import urllib.request,sys; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:3004/favicon.ico', timeout=4).status < 400 else 1)" || exit 1

# Argumen CLI mengalahkan gunicorn.conf.py dan GUNICORN_CMD_ARGS:
# di dalam kontainer harus listen 0.0.0.0 (pembatasan ke localhost dilakukan
# di docker-compose lewat port 127.0.0.1:3004). Jumlah worker bisa diatur
# lewat GUNICORN_CMD_ARGS="--workers=2" di .env.
CMD ["gunicorn", "-c", "gunicorn.conf.py", "--bind", "0.0.0.0:3004", "--pid", "/tmp/gunicorn.pid", "app:app"]

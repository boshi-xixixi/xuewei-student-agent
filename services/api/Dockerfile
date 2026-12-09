# syntax=docker/dockerfile:1

FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    UV_PROJECT_ENVIRONMENT=/opt/xuewei-venv \
    UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_PYTHON_DOWNLOADS=never \
    PATH=/opt/xuewei-venv/bin:$PATH \
    RUN_MIGRATIONS=false \
    LOCAL_STORAGE_DIR=/data/uploads

# poppler-utils：PDF 转图片；LibreOffice：旧版 Office 转换；Noto CJK：中文渲染。
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        tzdata \
        poppler-utils \
        poppler-data \
        libreoffice-writer \
        libreoffice-impress \
        libreoffice-calc \
        fonts-noto-cjk \
    && rm -rf /var/lib/apt/lists/*

RUN python -m pip install --index-url https://mirrors.aliyun.com/pypi/simple/ uv==0.7.12

RUN groupadd --system --gid 10001 xuewei \
    && useradd --system --uid 10001 --gid xuewei --create-home --home-dir /home/xuewei xuewei \
    && mkdir -p /data/uploads /app \
    && chown -R xuewei:xuewei /data/uploads

WORKDIR /app

# 先只复制依赖清单，尽量利用镜像层缓存。
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-install-project

COPY app ./app
COPY migrations ./migrations
COPY alembic.ini ./
COPY deploy/docker-entrypoint.sh /usr/local/bin/xuewei-entrypoint

# 安装项目本身，并确保入口脚本可执行、运行用户可读取应用文件。
RUN uv sync --frozen --no-dev \
    && chmod 0755 /usr/local/bin/xuewei-entrypoint \
    && chmod -R a+rX /app

USER xuewei

EXPOSE 8000
STOPSIGNAL SIGTERM

ENTRYPOINT ["xuewei-entrypoint"]
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000", "--proxy-headers", "--forwarded-allow-ips=*"]

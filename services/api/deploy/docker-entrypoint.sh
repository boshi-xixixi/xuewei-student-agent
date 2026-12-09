#!/bin/sh
set -eu

# 仅 API 服务通过 RUN_MIGRATIONS=true 执行迁移；Worker 必须保持 false，避免并发迁移。
is_true() {
    case "${1:-false}" in
        true|TRUE|True|1|yes|YES) return 0 ;;
        *) return 1 ;;
    esac
}

if is_true "${RUN_MIGRATIONS:-false}"; then
    echo "[entrypoint] RUN_MIGRATIONS=true，开始执行 Alembic 迁移。"
    alembic upgrade head

    # 管理员初始化与迁移共用同一个 API 入口；未提供邮箱时只迁移，不创建管理员。
    if [ -n "${ADMIN_EMAIL:-}" ]; then
        echo "[entrypoint] 执行幂等系统数据与管理员初始化。"
        python -m app.cli init --admin-email "$ADMIN_EMAIL"
    fi
fi

# 初始化完成后不再把一次性管理员密码传给常驻 API 进程。
unset ADMIN_INITIAL_PASSWORD

# 用 exec 让 uvicorn/ARQ 接收容器停止信号。
exec "$@"

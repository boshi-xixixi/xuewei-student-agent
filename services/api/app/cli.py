"""运维初始化命令。

用法：
  .venv/bin/python -m app.cli init --admin-email admin@example.com
  （通过 ADMIN_INITIAL_PASSWORD 环境变量传入密码，不写入 shell 历史或代码）
"""

import argparse
import asyncio
import os
import sys

from sqlalchemy import select

from app.core.database import SessionFactory
from app.core.security import hash_password
from app.models.notification import Rule, SystemFlag
from app.models.user import User, UserProfile
from app.modules.notification.defaults import DEFAULT_FLAGS, DEFAULT_RULES


async def initialize(admin_email: str | None, admin_password: str | None) -> None:
    """幂等补齐系统开关、默认规则和管理员；不重置已有用户数据。"""
    async with SessionFactory() as db:
        for key, enabled, description in DEFAULT_FLAGS:
            existing = await db.scalar(select(SystemFlag).where(SystemFlag.key == key))
            if existing is None:
                db.add(SystemFlag(key=key, enabled=enabled, description=description))
        for values in DEFAULT_RULES:
            existing = await db.scalar(
                select(Rule).where(
                    Rule.user_id.is_(None), Rule.trigger_type == values["trigger_type"]
                )
            )
            if existing is None:
                db.add(Rule(user_id=None, **values))
        if not admin_email:
            await db.commit()
            print("系统开关与默认规则已补齐（未指定管理员邮箱）")
            return
        email = admin_email.strip().lower()
        admin = await db.scalar(select(User).where(User.email == email))
        if admin is None:
            if not admin_password:
                raise RuntimeError("管理员不存在，必须通过 ADMIN_INITIAL_PASSWORD 提供初始密码")
            if (
                len(admin_password) < 8
                or not any(c.isalpha() for c in admin_password)
                or not any(c.isdigit() for c in admin_password)
            ):
                raise RuntimeError("管理员密码至少 8 位，且同时包含字母和数字")
            admin = User(
                email=email,
                password_hash=hash_password(admin_password),
                display_name="学委管理员",
                role="admin",
                status="active",
            )
            db.add(admin)
            await db.flush()
            db.add(UserProfile(user_id=admin.id))
            print(f"已创建管理员：{email}")
        else:
            if admin.role != "admin":
                raise RuntimeError("该邮箱已是普通用户；如需提权请明确使用 promote 子命令")
            print(f"管理员已存在，未修改密码：{email}")
        await db.commit()
        print("系统开关与默认规则已补齐")


async def promote(email: str) -> None:
    """把既有账号提升为管理员，不重置密码。"""
    async with SessionFactory() as db:
        user = await db.scalar(select(User).where(User.email == email.strip().lower()))
        if user is None:
            raise RuntimeError("用户不存在")
        user.role = "admin"
        user.status = "active"
        user.token_version += 1
        await db.commit()
        print(f"已提升为管理员，旧登录态已失效：{email}")


def main() -> None:
    """解析命令行参数并执行异步初始化。"""
    parser = argparse.ArgumentParser(description="学委后端运维命令")
    subparsers = parser.add_subparsers(dest="command", required=True)
    init_parser = subparsers.add_parser("init", help="补齐开关、规则并创建管理员")
    init_parser.add_argument("--admin-email", required=False)
    promote_parser = subparsers.add_parser("promote", help="把已有用户提升为管理员")
    promote_parser.add_argument("email")
    args = parser.parse_args()
    try:
        if args.command == "init":
            asyncio.run(initialize(args.admin_email, os.getenv("ADMIN_INITIAL_PASSWORD")))
        else:
            asyncio.run(promote(args.email))
    except RuntimeError as exc:
        print(f"初始化失败：{exc}", file=sys.stderr)
        raise SystemExit(1) from exc


if __name__ == "__main__":
    main()

"""企业邮件发送：支持 SMTP 与企业微信邮件 API；未配置时明确失败。"""

import asyncio
import html
import smtplib
import time
from email.header import Header
from email.mime.text import MIMEText
from email.utils import formataddr

import httpx

from app.core.config import settings
from app.core.errors import AppError

# 企业微信 access_token 进程内缓存；提前 5 分钟刷新，避免每次发信都取 token。
_wecom_token: str | None = None
_wecom_token_expires_at = 0.0
_wecom_token_lock = asyncio.Lock()


def email_configured() -> bool:
    """按所选通道判断最小配置是否完整。"""
    if settings.email_provider == "wecom_exmail":
        return bool(
            settings.wecom_corp_id and settings.wecom_mail_secret and settings.wecom_mail_from
        )
    if settings.email_provider == "smtp":
        return bool(settings.smtp_host and settings.smtp_from_email)
    return False


def _render_html(subject: str, body: str) -> str:
    """生成内联样式的简单邮件；转义正文，避免把用户输入解释成 HTML。"""
    safe_subject = html.escape(subject)
    safe_body = html.escape(body).replace("\n", "<br />")
    return (
        '<div style="margin:0;padding:24px;background:#F7F6F2;color:#1C1B19;'
        "font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',sans-serif;\">"
        '<div style="max-width:520px;margin:0 auto;background:#FFFFFF;'
        'border:1px solid #E7E4DC;border-radius:16px;padding:28px;">'
        '<div style="color:#2F5BEA;font-size:20px;font-weight:700;">学委</div>'
        f'<h1 style="font-size:18px;line-height:1.5;margin:20px 0 12px;">{safe_subject}</h1>'
        f'<p style="font-size:14px;line-height:1.9;margin:0;">{safe_body}</p>'
        '<p style="color:#77736B;font-size:12px;line-height:1.7;margin:24px 0 0;">'
        "这是一封系统邮件，请勿直接回复。若不是你本人操作，请忽略。</p>"
        "</div></div>"
    )


async def _wecom_access_token() -> str:
    """获取并缓存企业微信 access_token；不在日志中输出密钥或令牌。"""
    global _wecom_token, _wecom_token_expires_at
    async with _wecom_token_lock:
        if _wecom_token and time.monotonic() < _wecom_token_expires_at:
            return _wecom_token
        try:
            async with httpx.AsyncClient(timeout=15) as client:
                response = await client.get(
                    "https://qyapi.weixin.qq.com/cgi-bin/gettoken",
                    params={
                        "corpid": settings.wecom_corp_id,
                        "corpsecret": settings.wecom_mail_secret,
                    },
                )
                response.raise_for_status()
                data = response.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise AppError("EMAIL_SEND_FAILED", "企业邮件服务暂时不可用", 503) from exc
        if data.get("errcode") != 0 or not data.get("access_token"):
            raise AppError("EMAIL_SEND_FAILED", "企业邮件服务鉴权失败，请联系管理员", 503)
        expires_in = int(data.get("expires_in") or 7200)
        _wecom_token = str(data["access_token"])
        _wecom_token_expires_at = time.monotonic() + max(60, expires_in - 300)
        return _wecom_token


async def _send_wecom_email(to_email: str, subject: str, body: str) -> None:
    """通过企业微信邮件应用发送 HTML 邮件；errcode 非 0 视为失败。"""
    token = await _wecom_access_token()
    payload = {
        "to": {"emails": [to_email]},
        "subject": f"【学委】{subject}",
        "content": _render_html(subject, body),
        "content_type": "html",
    }
    try:
        async with httpx.AsyncClient(timeout=15) as client:
            response = await client.post(
                "https://qyapi.weixin.qq.com/cgi-bin/exmail/app/compose_send",
                params={"access_token": token},
                json=payload,
            )
            response.raise_for_status()
            data = response.json()
    except (httpx.HTTPError, ValueError) as exc:
        raise AppError("EMAIL_SEND_FAILED", "邮件发送失败，请稍后重试", 503) from exc
    if data.get("errcode") != 0:
        # token 失效时清除缓存，下一次发送重新获取；不把厂商响应直接返回客户端。
        if data.get("errcode") in {40014, 42001}:
            global _wecom_token, _wecom_token_expires_at
            _wecom_token = None
            _wecom_token_expires_at = 0.0
        raise AppError("EMAIL_SEND_FAILED", "邮件发送失败，请稍后重试或联系管理员", 503)


async def send_email(to_email: str, subject: str, body: str) -> None:
    """按配置通道发送邮件；不记录正文、验证码、授权码或 access_token。"""
    if not email_configured():
        raise AppError("EMAIL_NOT_CONFIGURED", "邮件服务尚未配置，请联系管理员", 503)

    if settings.email_provider == "wecom_exmail":
        await _send_wecom_email(to_email, subject, body)
        return

    def send_smtp_sync() -> None:
        """在线程中执行同步 SMTP 发送，兼容 SSL 465 与 STARTTLS 587。"""
        message = MIMEText(_render_html(subject, body), "html", "utf-8")
        message["Subject"] = Header(f"【学委】{subject}", "utf-8")
        message["From"] = formataddr(
            (str(Header(settings.smtp_from_name, "utf-8")), settings.smtp_from_email)
        )
        message["To"] = to_email
        if settings.smtp_use_ssl:
            client = smtplib.SMTP_SSL(settings.smtp_host, settings.smtp_port, timeout=15)
        else:
            client = smtplib.SMTP(settings.smtp_host, settings.smtp_port, timeout=15)
            client.starttls()
        try:
            if settings.smtp_username:
                client.login(settings.smtp_username, settings.smtp_password)
            client.sendmail(settings.smtp_from_email, [to_email], message.as_string())
        finally:
            client.quit()

    try:
        await asyncio.to_thread(send_smtp_sync)
    except (OSError, smtplib.SMTPException) as exc:
        raise AppError("EMAIL_SEND_FAILED", "邮件发送失败，请稍后重试或联系管理员", 503) from exc

import smtplib
from email.message import EmailMessage
from typing import Any, Dict
from .config import settings


def mask_email(email: str) -> str:
    parts = email.split("@", 1)
    if len(parts) != 2:
        return "***"
    local, domain = parts
    prefix = local[:2] if len(local) >= 2 else local[:1]
    return f"{prefix}***@{domain}"


def dispatch_email_securely(to_email: str, subject: str, body: str) -> Dict[str, Any]:
    smtp_user = settings.SMTP_USER.strip()
    smtp_pass = settings.SMTP_PASSWORD.replace(" ", "").strip()
    if not smtp_user or not smtp_pass:
        return {"sent_via_smtp": False, "reason": "SMTP_NOT_CONFIGURED"}

    sender = settings.SMTP_FROM.strip() or smtp_user
    msg = EmailMessage()
    msg["Subject"] = subject
    msg["From"] = f"Sarawak Dengue Guard <{sender}>"
    msg["To"] = to_email
    msg.set_content(body)

    try:
        if settings.SMTP_PORT == 465:
            with smtplib.SMTP_SSL(settings.SMTP_HOST, settings.SMTP_PORT, timeout=10) as server:
                server.login(smtp_user, smtp_pass)
                server.send_message(msg)
        else:
            with smtplib.SMTP(settings.SMTP_HOST, settings.SMTP_PORT, timeout=10) as server:
                server.ehlo()
                server.starttls()
                server.ehlo()
                server.login(smtp_user, smtp_pass)
                server.send_message(msg)
        return {"sent_via_smtp": True, "reason": "DELIVERED"}
    except Exception as exc:
        return {"sent_via_smtp": False, "reason": str(exc)}


def send_registration_pin_email(to_email: str, username: str, pin_code: str) -> Dict[str, Any]:
    body = (
        f"Hello {username},\n\n"
        f"Your 6-digit verification PIN for {to_email} is: {pin_code}\n\n"
        f"This PIN expires in 10 minutes.\n\n"
        f"Regards,\n"
        f"Sarawak Dengue Guard"
    )
    return dispatch_email_securely(
        to_email=to_email,
        subject="Sarawak Dengue Guard - Verify Your Email",
        body=body,
    )


def send_reset_pin_email(to_email: str, username: str, pin_code: str) -> Dict[str, Any]:
    body = (
        f"Hello {username},\n\n"
        f"Your 6-digit password PIN for {to_email} is: {pin_code}\n\n"
        f"This PIN expires in 10 minutes.\n\n"
        f"Regards,\n"
        f"Sarawak Dengue Guard"
    )
    return dispatch_email_securely(
        to_email=to_email,
        subject="Sarawak Dengue Guard - Password Verification PIN",
        body=body,
    )


def send_username_recovery_email(to_email: str, username: str) -> Dict[str, Any]:
    body = (
        f"Hello,\n\n"
        f"Your username registered with {to_email} is: {username}\n\n"
        f"Regards,\n"
        f"Sarawak Dengue Guard"
    )
    return dispatch_email_securely(
        to_email=to_email,
        subject="Sarawak Dengue Guard - Username Recovery",
        body=body,
    )


def send_pdf_report_email(to_email: str, admin_name: str, ref_no: str, pdf_bytes: bytes, filename: str) -> None:
    smtp_user = settings.SMTP_USER.strip()
    smtp_pass = settings.SMTP_PASSWORD.replace(" ", "").strip()
    if not smtp_user or not smtp_pass:
        raise RuntimeError("SMTP sender not configured in .env yet.")
    sender = settings.SMTP_FROM.strip() or smtp_user
    msg = EmailMessage()
    msg["Subject"] = f"Sarawak Dengue Guard - Audit Report ({ref_no})"
    msg["From"] = f"Sarawak Dengue Guard <{sender}>"
    msg["To"] = to_email
    body = (
        f"Hello {admin_name},\n\n"
        f"Attached is the official PDF audit report ({ref_no}).\n\n"
        f"Regards,\n"
        f"Sarawak Dengue Guard"
    )
    msg.set_content(body)
    msg.add_attachment(pdf_bytes, maintype="application", subtype="pdf", filename=filename)
    if settings.SMTP_PORT == 465:
        with smtplib.SMTP_SSL(settings.SMTP_HOST, settings.SMTP_PORT, timeout=15) as server:
            server.login(smtp_user, smtp_pass)
            server.send_message(msg)
    else:
        with smtplib.SMTP(settings.SMTP_HOST, settings.SMTP_PORT, timeout=15) as server:
            server.ehlo()
            server.starttls()
            server.ehlo()
            server.login(smtp_user, smtp_pass)
            server.send_message(msg)
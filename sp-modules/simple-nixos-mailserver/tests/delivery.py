import html
import imaplib
import re
import smtplib
import ssl
import time
from email.message import EmailMessage

from sp_test import (
    API_URL,
    CA_FILE,
    DOMAIN,
    checked_request,
    create_user,
    http_session,
    login_user_panel,
)

SUBJECT = "Acorns delivery"


def create_mail_password(session):
    response = checked_request(
        session.post(
            f"{API_URL}/user/email-passwords/create",
            data={"display_name": "Test"},
            timeout=30,
        ),
        "mail password creation",
    )
    match = re.search(r"<code[^>]*>([^<]+)</code>", response.text)
    assert match is not None
    return html.unescape(match.group(1)).strip()


def test_mail_delivery(username, mail_password):
    context = ssl.create_default_context(cafile=CA_FILE)
    address = f"{username}@{DOMAIN}"

    message = EmailMessage()
    message["From"] = address
    message["To"] = address
    message["Subject"] = SUBJECT
    message.set_content("joking\n")

    with smtplib.SMTP_SSL(DOMAIN, 465, context=context, timeout=30) as smtp:
        smtp.login(address, mail_password)
        smtp.send_message(message)

    for _attempt in range(30):
        try:
            with imaplib.IMAP4_SSL(DOMAIN, 993, ssl_context=context) as imap:
                imap.login(address, mail_password)
                imap.select("INBOX")
                status, messages = imap.search(None, "SUBJECT", f'"{SUBJECT}"')
                if status == "OK" and messages[0]:
                    return
        except imaplib.IMAP4.error:
            pass
        time.sleep(1)

    raise AssertionError("The test message was not delivered to the IMAP inbox")


def main():
    user = create_user("deer")
    with http_session() as session:
        login_user_panel(session, user)
        mail_password = create_mail_password(session)
    test_mail_delivery(user.username, mail_password)


if __name__ == "__main__":
    main()

import base64
import hashlib
import secrets
import subprocess
from dataclasses import dataclass
from urllib.parse import parse_qs, urlparse, urlunparse

import pyotp

from .http import API_URL, DOMAIN, checked_request, http_session

KANIDM_URL = f"https://auth.{DOMAIN}"


def kanidm_post(session, path, payload, **kwargs):
    response = session.post(f"{KANIDM_URL}{path}", json=payload, timeout=30, **kwargs)
    return checked_request(response, f"Kanidm POST {path}")


def graphql(session, api_token, query, variables):
    response = checked_request(
        session.post(
            f"{API_URL}/graphql",
            headers={"Authorization": f"Bearer {api_token}"},
            json={"query": query, "variables": variables},
            timeout=30,
        ),
        "GraphQL request",
    )
    result = response.json()
    assert "errors" not in result, result
    return result["data"]


def totp_code(secret):
    base32_secret = base64.b32encode(bytes(secret["secret"])).decode()
    totp = pyotp.TOTP(
        base32_secret,
        digits=secret["digits"],
        interval=secret["step"],
        digest=getattr(hashlib, secret["algo"].lower()),
    )
    return int(totp.now())


@dataclass(frozen=True, repr=False)
class User:
    username: str
    password: str
    totp_secret: dict

    def auth_token(self):
        # Kanidm keeps authentication state in session cookies.
        with http_session() as session:
            return _authenticate(session, self)


def create_user(username: str) -> User:
    """Create an SP user and enroll a random password and TOTP in Kanidm."""
    with http_session() as session:
        api_token = subprocess.check_output(["sp-print-api-token"], text=True).strip()
        password = secrets.token_urlsafe(24)
        result = graphql(
            session,
            api_token,
            """
            mutation CreateUser($username: String!) {
              users {
                createUser(user: {username: $username}) {
                  success
                  code
                  message
                }
              }
            }
            """,
            {"username": username},
        )["users"]["createUser"]
        assert result["success"], result

        result = graphql(
            session,
            api_token,
            """
            mutation GeneratePasswordResetLink($username: String!) {
              users {
                generatePasswordResetLink(username: $username) {
                  success
                  code
                  message
                  passwordResetLink
                }
              }
            }
            """,
            {"username": username},
        )["users"]["generatePasswordResetLink"]
        assert result["success"], result

        intent_token = parse_qs(urlparse(result["passwordResetLink"]).query)["token"][0]
        credential_session, _ = kanidm_post(
            session, "/v1/credential/_exchange_intent", intent_token
        ).json()

        def update(change):
            return kanidm_post(
                session, "/v1/credential/_update", [change, credential_session]
            )

        update({"password": password})
        totp_secret = update("totpgenerate").json()["mfaregstate"]["TotpCheck"]
        status = update({"totpverify": [totp_code(totp_secret), "Test"]}).json()
        assert status["can_commit"], "Kanidm rejected credential enrollment"
        kanidm_post(session, "/v1/credential/_commit", credential_session)
        return User(username, password, totp_secret)


def _authenticate(session, user):
    def step(payload):
        return kanidm_post(session, "/v1/auth", {"step": payload}).json()["state"]

    step({"init": user.username})
    state = step({"begin": "passwordmfa"})
    while "success" not in state:
        allowed = state["continue"]
        if "totp" in allowed:
            credential = {"totp": totp_code(user.totp_secret)}
        elif "password" in allowed:
            credential = {"password": user.password}
        else:
            raise AssertionError(f"Unsupported Kanidm auth state: {state}")
        state = step({"cred": credential})

    return state["success"]


def login_user_panel(session, user: User):
    """Authenticate a fresh HTTP session to the SelfPrivacy user panel."""
    user_token = user.auth_token()
    response = session.get(
        f"{API_URL}/login/oauth",
        allow_redirects=False,
        timeout=30,
    )
    assert response.is_redirect
    browser_authorization_url = response.headers["Location"]

    parsed = urlparse(browser_authorization_url)
    authorization_url = urlunparse(
        parsed._replace(path="/oauth2/authorise", fragment="")
    )
    response = checked_request(
        session.get(
            authorization_url,
            headers={"Authorization": f"Bearer {user_token}"},
            allow_redirects=False,
            timeout=30,
        ),
        "OAuth authorization",
    )

    consent_token = response.json()["ConsentRequested"]["consent_token"]
    response = kanidm_post(
        session,
        "/oauth2/authorise/permit",
        consent_token,
        headers={"Authorization": f"Bearer {user_token}"},
        allow_redirects=False,
    )
    callback_url = response.headers["Location"]
    response = session.get(
        callback_url,
        allow_redirects=False,
        timeout=30,
    )
    assert response.is_redirect

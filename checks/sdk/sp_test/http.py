import os
import time

import requests

DOMAIN = os.environ["SP_TEST_DOMAIN"]
API_URL = f"https://api.{DOMAIN}"
CA_FILE = "/etc/ssl/certs/ca-certificates.crt"


def http_session():
    session = requests.Session()
    session.verify = CA_FILE
    return session


def wait_for_url(url: str, *, timeout: int = 120) -> requests.Response:
    deadline = time.monotonic() + timeout
    with http_session() as session:
        while True:
            try:
                response = session.get(url, timeout=10, allow_redirects=False)
                response.raise_for_status()
                return response
            except requests.RequestException:
                if time.monotonic() >= deadline:
                    raise
                time.sleep(1)


def service_url(path: str = "/") -> str:
    subdomain = os.environ["SP_TEST_SUBDOMAIN"]
    if not subdomain:
        raise ValueError("No configured subdomain")
    if not path.startswith("/"):
        raise ValueError("Expected an absolute request path")
    return f"https://{subdomain}.{DOMAIN}{path}"


def get(path: str = "/", *, timeout: int = 120) -> str:
    return wait_for_url(service_url(path), timeout=timeout).text


def get_json(path: str = "/", *, timeout: int = 120):
    return wait_for_url(service_url(path), timeout=timeout).json()


def checked_request(response, description):
    try:
        response.raise_for_status()
    except requests.HTTPError as error:
        raise AssertionError(
            f"{description} failed: HTTP {response.status_code}"
        ) from error
    return response

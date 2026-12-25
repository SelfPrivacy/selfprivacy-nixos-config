import secrets
import subprocess

from sp_test import http_session, service_url


def occ(*args):
    return subprocess.check_output(
        ["nextcloud-occ", "--no-interaction", *args], text=True
    ).strip()


def main():
    username = "dav-test"
    occ("user:add", "--generate-password", username)
    password = occ("user:auth-tokens:add", username).splitlines()[-1]

    folder = service_url(f"/remote.php/dav/files/{username}/integration-test")
    file_url = f"{folder}/test.bin"
    content = secrets.token_bytes(65536)

    with http_session() as session:
        session.auth = (username, password)

        def request(method, url, expected, data=None):
            response = session.request(
                method, url, data=data, timeout=30, allow_redirects=False
            )
            assert (
                response.status_code == expected
            ), f"{method} {url}: expected {expected}, got {response.status_code}"
            return response

        request("MKCOL", folder, 201)
        request("PUT", file_url, 201, content)
        downloaded = request("GET", file_url, 200)
        assert downloaded.content == content, "WebDAV download differs from upload"
        request("DELETE", file_url, 204)
        request("GET", file_url, 404)
        request("DELETE", folder, 204)


if __name__ == "__main__":
    main()

import json
import subprocess

from sp_test import get_json

result = subprocess.check_output(
    ["systemctl", "show", "nextcloud-setup.service", "-p", "Result", "--value"],
    text=True,
).strip()
assert result == "success", result

status = get_json("/status.php")
assert status["installed"], status
assert not status["maintenance"], status
assert not status["needsDbUpgrade"], status

apps = json.loads(
    subprocess.check_output(["nextcloud-occ", "app:list", "--output=json"])
)
for app in ("user_ldap", "user_oidc"):
    assert app in apps["enabled"], f"{app} is not enabled"

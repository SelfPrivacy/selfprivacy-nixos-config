from sp_test import get, get_json

assert "A painless, self-hosted Git service" in get("/")
assert get_json("/api/healthz")["status"] == "pass"

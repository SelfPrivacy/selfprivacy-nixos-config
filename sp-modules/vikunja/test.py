from sp_test import get_json

assert "version" in get_json("/api/v1/info")

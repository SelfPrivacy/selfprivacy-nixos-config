from sp_test import get_json

assert get_json("/_matrix/client/versions")["versions"]

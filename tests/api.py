"""Tiny client for the LOCAL Supabase stack, shared by the tests and the demo data script."""
import json, subprocess, urllib.request, urllib.error

env = dict(l.split("=", 1) for l in subprocess.run(["supabase", "status", "-o", "env"], capture_output=True, text=True).stdout.splitlines() if "=" in l)
env = {k: v.strip('"') for k, v in env.items()}
URL, KEY = env["API_URL"], env["PUBLISHABLE_KEY"]
assert "127.0.0.1" in URL, "local stack only"


class ApiError(Exception):
    pass


def call(method, path, body=None, token=None, prefer="return=representation"):
    headers = {"apikey": KEY, "Content-Type": "application/json", "Prefer": prefer}
    if token:
        headers["Authorization"] = "Bearer " + token
    req = urllib.request.Request(URL + path, json.dumps(body).encode() if body is not None else None, headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=20) as r:
            raw = r.read()
            return json.loads(raw) if raw else None
    except urllib.error.HTTPError as e:
        raise ApiError(f"{e.code} {e.read().decode()}") from None


def sql(q):
    p = subprocess.run(["docker", "exec", "-i", "supabase_db_aaruush-crew", "psql", "-U", "postgres", "-qAt", "-v", "ON_ERROR_STOP=1"],
                       input=q, capture_output=True, text=True)
    if p.returncode:
        raise ApiError(p.stderr)
    return p.stdout.strip()


class User:
    def __init__(self, email, code=None, password="password123"):
        self.email = email
        body = {"email": email, "password": password}
        if code:
            r = call("POST", "/auth/v1/signup", {**body, "data": {"code": code}})
        else:
            r = call("POST", "/auth/v1/token?grant_type=password", body)
        self.token, self.id = r["access_token"], r["user"]["id"]

    def rpc(self, fn, **a):
        return call("POST", "/rest/v1/rpc/" + fn, a, self.token)

    def get(self, q):
        return call("GET", "/rest/v1/" + q, token=self.token)

    def post(self, table, **row):
        return call("POST", "/rest/v1/" + table, row, self.token)[0]

    def patch(self, q, **row):
        return call("PATCH", "/rest/v1/" + q, row, self.token)

    def delete(self, q):
        return call("DELETE", "/rest/v1/" + q, token=self.token)


def first_admin(email, name):
    code = sql(open("supabase/first_admin.sql").read().replace("CHANGE_ME@example.com", email).replace("CHANGE ME", name))
    return User(email, code)

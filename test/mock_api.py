"""Minimal Heroku Platform API stand-in for the test suite.

Serves canned responses from ROUTES and appends every request to the log
file given as the second argument, one JSON object per line.
"""

import json
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer

APP = {
    "id": "app-id",
    "name": "example-app",
    "acm": False,
    "git_url": "https://git.heroku.com/example-app.git",
    "web_url": "https://example-app.herokuapp.com/",
    "maintenance": False,
    "owner": {"email": "user@example.com"},
    "region": {"name": "us"},
    "repo_size": 2048,
    "slug_size": 10485760,
    "stack": {"name": "heroku-24"},
    "team": None,
    "space": None,
}

RELEASE = {
    "id": "release-id",
    "version": 7,
    "current": True,
    "description": "Deploy abc123",
    "status": "succeeded",
    "created_at": "2025-01-01T12:00:00Z",
    "user": {"email": "user@example.com"},
    "addon_plan_names": ["heroku-postgresql:essential-0"],
}

ROUTES = {
    ("GET", "/account"): {"email": "user@example.com"},
    ("GET", "/users/~/apps"): [
        APP,
        dict(APP, name="eu-app", region={"name": "eu"}),
        dict(APP, name="shared-app", owner={"email": "other@example.com"}),
    ],
    ("GET", "/apps/example-app"): APP,
    ("PATCH", "/apps/example-app"): dict(APP, name="renamed-app"),
    ("POST", "/apps"): dict(APP, name="new-app"),
    ("DELETE", "/apps/example-app"): APP,
    ("GET", "/apps/example-app/addons"): [
        {"id": "addon-id", "name": "postgresql-curved-1", "state": "provisioned",
         "plan": {"name": "heroku-postgresql:essential-0"}, "app": {"name": "example-app"}},
    ],
    ("GET", "/apps/example-app/collaborators"): [
        {"user": {"email": "user@example.com"}, "role": "owner"},
        {"user": {"email": "friend@example.com"}, "role": "collaborator"},
    ],
    ("GET", "/apps/example-app/formation"): [
        {"type": "web", "quantity": 1, "size": "Basic", "command": "npm start"},
        {"type": "worker", "quantity": 0, "size": "Basic", "command": "node worker.js"},
    ],
    ("PATCH", "/apps/example-app/formation"): [
        {"type": "web", "quantity": 2, "size": "Standard-1X", "command": "npm start"},
    ],
    ("GET", "/apps/example-app/config-vars"): {"DATABASE_URL": "postgres://x", "GREETING": "hello world"},
    ("PATCH", "/apps/example-app/config-vars"): {"DATABASE_URL": "postgres://x", "FOO": "bar"},
    ("GET", "/apps/example-app/releases"): [RELEASE],
    ("GET", "/apps/example-app/releases/6"): dict(RELEASE, id="release-6", version=6, current=False),
    ("POST", "/apps/example-app/releases"): dict(RELEASE, version=8),
    ("GET", "/apps/example-app/dynos"): [
        {"name": "web.1", "type": "web", "size": "Basic", "state": "up",
         "command": "npm start", "updated_at": "2025-01-01T12:00:00Z"},
    ],
    ("POST", "/apps/example-app/dynos"): {"name": "run.1234", "size": "Basic",
                                          "attach_url": "rendezvous://rendezvous.example.com:5000/secret"},
    ("DELETE", "/apps/example-app/formation/web/dynos"): {},
    ("GET", "/apps/example-app/domains"): [
        {"hostname": "example-app.herokuapp.com", "kind": "heroku", "cname": None},
        {"hostname": "www.example.com", "kind": "custom", "cname": "abc.herokudns.com", "sni_endpoint": None},
    ],
    ("GET", "/apps/example-app/buildpack-installations"): [
        {"ordinal": 1, "buildpack": {"name": "heroku/ruby", "url": "https://buildpack-registry.example/ruby"}},
    ],
    ("PUT", "/apps/example-app/buildpack-installations"): [
        {"ordinal": 0, "buildpack": {"name": "heroku/nodejs", "url": "x"}},
        {"ordinal": 1, "buildpack": {"name": "heroku/ruby", "url": "y"}},
    ],
    ("GET", "/regions"): [
        {"name": "us", "description": "United States", "private_capable": False},
        {"name": "virginia", "description": "Virginia, United States", "private_capable": True},
    ],
}

# Two pages served for GET /apps to exercise Range pagination.
PAGES = {
    None: (206, [dict(APP, name="page-one")], "name ]page-one..; max=1"),
    "name ]page-one..; max=1": (200, [dict(APP, name="page-two")], None),
}


class Handler(BaseHTTPRequestHandler):
    def _serve(self):
        length = int(self.headers.get("Content-Length") or 0)
        body = self.rfile.read(length).decode() if length else ""
        with open(LOG, "a") as log:
            log.write(json.dumps({
                "method": self.command, "path": self.path, "body": body,
                "range": self.headers.get("Range"), "accept": self.headers.get("Accept"),
                "authorization": self.headers.get("Authorization"),
            }) + "\n")

        status, headers = 200, {}
        if self.headers.get("Authorization") != "Bearer test-token":
            status, payload = 401, {"id": "unauthorized", "message": "Invalid credentials provided."}
        elif (self.command, self.path) == ("GET", "/apps"):
            status, payload, next_range = PAGES[self.headers.get("Range")]
            if next_range:
                headers["Next-Range"] = next_range
        elif (self.command, self.path) in ROUTES:
            payload = ROUTES[(self.command, self.path)]
        else:
            status, payload = 404, {"id": "not_found", "message": "Couldn't find that app."}

        data = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        for key, value in headers.items():
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(data)

    do_GET = do_POST = do_PATCH = do_PUT = do_DELETE = _serve

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    PORT_FILE, LOG = sys.argv[1], sys.argv[2]
    server = HTTPServer(("127.0.0.1", 0), Handler)
    with open(PORT_FILE, "w") as f:
        f.write(str(server.server_port))
    server.serve_forever()

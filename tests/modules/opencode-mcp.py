"""Exercise the installed stdio entry points without contacting upstream APIs."""

import json
import os
import selectors
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def check(command, environment, expected):
    with tempfile.TemporaryFile(mode="w+t") as log:
        process = subprocess.Popen(
            [command],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=log,
            env=dict(os.environ, **environment),
        )
        selector = selectors.DefaultSelector()
        selector.register(process.stdout, selectors.EVENT_READ)
        buffer = b""

        def send(message):
            process.stdin.write(json.dumps({"jsonrpc": "2.0", **message}).encode() + b"\n")
            process.stdin.flush()

        def receive(identifier):
            nonlocal buffer
            deadline = time.monotonic() + 60
            while time.monotonic() < deadline:
                if b"\n" in buffer:
                    line, buffer = buffer.split(b"\n", 1)
                    message = json.loads(line)
                    if message.get("id") == identifier:
                        assert "error" not in message, message
                        return message["result"]
                    continue
                assert selector.select(max(0, deadline - time.monotonic())), "MCP response timed out"
                chunk = os.read(process.stdout.fileno(), 65536)
                assert chunk, f"{command} closed stdout"
                buffer += chunk
            raise TimeoutError("MCP response timed out")

        try:
            send({"id": 1, "method": "initialize", "params": {
                "protocolVersion": "2025-03-26",
                "capabilities": {},
                "clientInfo": {"name": "shvedpkgs-package-check", "version": "1"},
            }})
            initialized = receive(1)
            assert "tools" in initialized["capabilities"], initialized
            send({"method": "notifications/initialized"})
            tools = set()
            cursor = None
            identifier = 2
            while True:
                send({"id": identifier, "method": "tools/list",
                      "params": {} if cursor is None else {"cursor": cursor}})
                result = receive(identifier)
                tools.update(tool["name"] for tool in result["tools"])
                cursor = result.get("nextCursor")
                if not cursor:
                    break
                identifier += 1
            assert expected <= tools, (expected - tools, sorted(tools))
            print(f"{command}: initialized; {len(tools)} tools available")
        except Exception:
            log.seek(0)
            print(log.read())
            raise
        finally:
            process.terminate()
            try:
                process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=10)
            selector.close()
            process.stdin.close()
            process.stdout.close()


check("mcp-atlassian", {
    "JIRA_URL": "https://jira.invalid",
    "JIRA_PERSONAL_TOKEN": "package-check-placeholder",
    "CONFLUENCE_URL": "https://confluence.invalid",
    "CONFLUENCE_PERSONAL_TOKEN": "package-check-placeholder",
}, {"jira_search", "confluence_search"})

check("mcp-gitlab", {
    "GITLAB_API_URL": "https://gitlab.invalid/api/v4",
    "GITLAB_PERSONAL_ACCESS_TOKEN": "package-check-placeholder",
}, {"list_projects", "get_issue"})


class GitLabFixture(BaseHTTPRequestHandler):
    requests = set()
    responses = {
        "/api/v4/version": {"version": "18.0.0", "revision": "package-check", "enterprise": False},
        "/api/v4/personal_access_tokens/self": {
            "id": 1, "user_id": 1, "scopes": ["api"],
            "active": True, "revoked": False, "expires_at": "2099-12-31",
        },
        "/api/v4/user": {"id": 1, "username": "package-check", "is_admin": False},
    }

    def do_GET(self):
        path = self.path.partition("?")[0]
        self.requests.add(path)
        response = self.responses.get(path)
        body = json.dumps(response or {"message": "not found"}).encode()
        self.send_response(200 if response is not None else 404)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


# This server probes GitLab at startup. Answer locally so the check verifies
# its catalog after successful discovery without using real credentials.
with ThreadingHTTPServer(("127.0.0.1", 0), GitLabFixture) as gitlab:
    thread = threading.Thread(target=gitlab.serve_forever, daemon=True)
    thread.start()
    try:
        check("gitlab-mcp-server", {
            "GITLAB_URL": f"http://127.0.0.1:{gitlab.server_port}",
            "GITLAB_TOKEN": "glpat-package-check-placeholder",
            "GITLAB_MCP_TIER": "free",
            "GITLAB_MCP_TOOL_SURFACE": "dynamic",
        }, {"gitlab_find_action", "gitlab_execute_action"})
        assert GitLabFixture.responses.keys() <= GitLabFixture.requests, GitLabFixture.requests
    finally:
        gitlab.shutdown()
        thread.join(timeout=5)

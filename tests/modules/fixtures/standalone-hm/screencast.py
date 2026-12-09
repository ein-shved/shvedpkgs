"""Drive the real browser page; desktop consent is supplied by the VM keyboard."""

import base64
import json
from pathlib import Path
import sys
import time
import urllib.request

import websocket


PAGE = "http://127.0.0.1:8765/"


def targets():
    with urllib.request.urlopen("http://127.0.0.1:9222/json", timeout=10) as response:
        return json.load(response)


class DevTools:
    def __init__(self, url):
        self.connection = websocket.create_connection(url, timeout=10, suppress_origin=True)
        self.request_id = 0

    def call(self, method, **params):
        self.request_id += 1
        self.connection.send(json.dumps({"id": self.request_id, "method": method, "params": params}))
        while True:
            reply = json.loads(self.connection.recv())
            if reply.get("id") == self.request_id:
                assert "error" not in reply, reply
                return reply["result"]

    def evaluate(self, expression):
        result = self.call("Runtime.evaluate", expression=expression, returnByValue=True)
        assert "exceptionDetails" not in result, result
        return result["result"].get("value")


action = sys.argv[1]
if action == "open":
    with urllib.request.urlopen("http://127.0.0.1:9222/json/version", timeout=10) as response:
        browser = DevTools(json.load(response)["webSocketDebuggerUrl"])
    created = browser.call("Target.createTarget", url=PAGE)["targetId"]
    print("Created capture target:", created, flush=True)
    deadline = time.monotonic() + 15
    while True:
        target = next((target for target in targets() if target["id"] == created), None)
        if target and target.get("url") == PAGE:
            page = DevTools(target["webSocketDebuggerUrl"])
            if page.evaluate("typeof screenCast") == "object":
                break
        assert time.monotonic() < deadline, target
        time.sleep(0.2)
    page.call("Page.bringToFront")
    page.evaluate("document.querySelector('#share').focus()")
    assert page.evaluate("document.activeElement.id") == "share"
    print(json.dumps(page.evaluate("screenCast.state()")), flush=True)
else:
    target = next((target for target in targets() if target.get("type") == "page" and target.get("url") == PAGE), None)
    if action == "close":
        if target:
            page = DevTools(target["webSocketDebuggerUrl"])
            page.evaluate("screenCast.stop()")
            with urllib.request.urlopen("http://127.0.0.1:9222/json/version", timeout=10) as response:
                browser = DevTools(json.load(response)["webSocketDebuggerUrl"])
            assert browser.call("Target.closeTarget", targetId=target["id"])["success"]
        policy = next(target for target in targets() if target.get("url", "").rstrip("/").endswith("://policy"))
        DevTools(policy["webSocketDebuggerUrl"]).call("Page.bringToFront")
    else:
        assert target is not None, targets()
        page = DevTools(target["webSocketDebuggerUrl"])
        if action == "blue":
            page.evaluate("screenCast.marker('blue')")
        elif action == "frame":
            name = sys.argv[2]
            frame = page.evaluate(f"screenCast.frame({json.dumps(name)})")
            assert frame is not None, page.evaluate("screenCast.state()")
            png = frame.pop("png")
            assert png.startswith("data:image/png;base64,"), png[:80]
            Path(f"/tmp/screencast-{name}.png").write_bytes(base64.b64decode(png.split(",", 1)[1], validate=True))
            Path(f"/tmp/screencast-{name}.json").write_text(json.dumps(frame))
            print(json.dumps(frame), flush=True)
        elif action == "state":
            state = page.evaluate("screenCast.state()")
            print(json.dumps(state), flush=True)
            assert state["error"] is None, state
        else:
            raise ValueError(action)

{ pkgs, lib }:
pkgs.writers.writePython3 "codex-config-client"
  {
    libraries = [ pkgs.python3Packages.websockets ];
  }
  ''
    import json
    import os
    import selectors
    import subprocess
    import sys
    import time
    from websockets.sync.client import unix_connect

    CODEX = "${lib.getExe pkgs.codex}"

    child = None
    remote = None
    try:
        if sys.argv[1] == "local":
            child = subprocess.Popen(
                [CODEX, "app-server", "--stdio", "--strict-config"],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
            )
            selector = selectors.DefaultSelector()
            selector.register(child.stdout, selectors.EVENT_READ)
            buffered = bytearray()
        else:
            remote = unix_connect(
                os.path.join(
                    os.environ["CODEX_HOME"],
                    "app-server-control/app-server-control.sock",
                ),
                uri="ws://localhost/rpc", open_timeout=30, close_timeout=5,
            )

        def request(identifier, method, params):
            payload = json.dumps(
                {"id": identifier, "method": method, "params": params}
            )
            if remote is not None:
                remote.send(payload)
            else:
                child.stdin.write((payload + "\n").encode())
                child.stdin.flush()
            deadline = time.monotonic() + 30
            while True:
                assert (
                    time.monotonic() < deadline
                ), "app-server response timed out"
                if remote is not None:
                    line = remote.recv(timeout=deadline - time.monotonic())
                else:
                    while b"\n" not in buffered:
                        remaining = deadline - time.monotonic()
                        assert (
                            remaining > 0 and selector.select(remaining)
                        ), "app-server response timed out"
                        chunk = os.read(child.stdout.fileno(), 65536)
                        assert chunk, "app-server closed output"
                        buffered.extend(chunk)
                    line, _, rest = buffered.partition(b"\n")
                    buffered[:] = rest
                reply = json.loads(line)
                if reply.get("id") == identifier:
                    assert "error" not in reply, reply
                    return reply["result"]

        request(
            1, "initialize",
            {"clientInfo": {"name": "codex-config-test", "version": "1"}},
        )
        result = request(2, "config/read", {"includeLayers": True})
        config = result["config"]
        system = next(
            (
                layer["config"] for layer in result["layers"]
                if layer["name"]["type"] == "system"
            ),
            None,
        )
        print(json.dumps({
            "effort": config["model_reasoning_effort"],
            "verbosity": config.get("model_verbosity"),
            "status_line": config["tui"]["status_line"],
            "vim": config["tui"]["vim_mode_default"],
            "animations": config["tui"].get("animations"),
            "system_keys": sorted(system) if system is not None else None,
        }))
    finally:
        if remote is not None:
            remote.close()
        if child is not None:
            child.terminate()
            try:
                child.wait(timeout=5)
            except subprocess.TimeoutExpired:
                child.kill()
                child.wait()
  ''

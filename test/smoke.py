"""Exercise the installed programs, including a real PTY and a private X display."""
import contextlib
import http.client
import os
from pathlib import Path
import pty
import select
import socket
import subprocess as sp
import sys
import tempfile
import termios
import time


def binary(name):
    if len(sys.argv) > 1:
        return str(Path(sys.argv[1]).absolute() / name)
    return sp.check_output(["cabal", "list-bin", "exe:" + name], text=True).strip()


def session(name, commands, *args):
    result = sp.run([binary(name), *args], input=commands + ":quit\n",
                    capture_output=True, text=True, timeout=15)
    print(name, result.stdout, flush=True)
    assert result.returncode == 0 and "bye" in result.stdout, result.stderr
    return result.stdout


@contextlib.contextmanager
def running(args, **kwargs):
    with sp.Popen(args, **kwargs) as process:
        try:
            yield process
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=5)


def expect(fd, marker):
    deadline = time.monotonic() + 10
    buf = b""
    while marker not in buf:
        left = deadline - time.monotonic()
        if left <= 0 or not select.select([fd], [], [], left)[0]:
            raise TimeoutError((marker, buf[-500:]))
        chunk = os.read(fd, 8192)
        if not chunk:
            raise EOFError(buf[-500:])
        buf += chunk
    return buf


def brick():
    master, slave = pty.openpty()
    try:
        termios.tcsetwinsize(slave, (32, 100))
        with running([binary("brick-game")], stdin=slave, stdout=slave,
                     env=dict(os.environ, TERM="xterm-256color")) as game:
            expect(master, b"RELAY")
            os.write(master, b":step 10\r:status\r")
            expect(master, b"rocks")
            os.write(master, b"q")
            assert game.wait(timeout=5) == 0
            print("brick-game PTY prompt, step, status, quit")
    finally:
        os.close(master)
        os.close(slave)


def gloss():
    with running(["Xvfb", "-displayfd", "1", "-screen", "0", "1100x700x24", "-nolisten", "tcp"],
                 stdout=sp.PIPE) as display:
        number = expect(display.stdout.fileno(), b"\n").decode().strip()
        env = dict(os.environ, DISPLAY=":" + number, LIBGL_ALWAYS_SOFTWARE="1")
        with running([binary("gloss-game")], stdin=sp.PIPE, stdout=sp.PIPE, env=env) as game:
            def command(line):
                game.stdin.write(line.encode() + b"\n")
                game.stdin.flush()
                reply = expect(game.stdout.fileno(), b"> ")
                print(line, reply.decode().strip())
                return reply

            expect(game.stdout.fileno(), b"> ")
            assert b"ok" in command("step 10")
            assert b"#10 " in command("status")
            sp.run(["xdotool", "search", "--sync", "--onlyvisible", "--name", "Relay 07",
                    "windowfocus", "key", "space", "w"], env=env, timeout=5, check=True)
            deadline = time.monotonic() + 5
            while b"fuel 49" not in command("status"):
                assert time.monotonic() < deadline
            game.stdin.write(b":quit\n")
            game.stdin.flush()
            assert game.wait(timeout=5) == 0


def http_server(name, root):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
    static = name == "static-server"
    args = ["-d", root, "-p", str(port)] if static else [str(port)]
    with running([binary(name), *args], stdin=sp.PIPE, stdout=sp.PIPE) as server:
        def get(path):
            with contextlib.closing(http.client.HTTPConnection("127.0.0.1", port, timeout=5)) as conn:
                conn.request("GET", path)
                response = conn.getresponse()
                return response.status, response.read()

        def command(line, marker):
            server.stdin.write(line.encode() + b"\n")
            server.stdin.flush()
            reply = expect(server.stdout.fileno(), b"> ")
            print(name, line, reply.decode().strip())
            assert marker in reply

        expect(server.stdout.fileno(), b"> ")
        deadline = time.monotonic() + 5
        while True:
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=1):
                    break
            except ConnectionRefusedError:
                assert time.monotonic() < deadline
                time.sleep(0.02)
        if static:
            assert get("/hello.txt") == (200, b"Hello")
            command("maintenance", b"ok")
            assert get("/hello.txt")[0] == 503
            command("resume", b"ok")
            assert get("/hello.txt") == (200, b"Hello")
            command("status", b"requests=3 maintenance=False")
        else:
            command("set 7", b"ok")
            assert get("/plustwo")[0] == 302
            command("status", b"9")
            assert get("/") == (200, b"9")
        server.stdin.write(b":quit\n")
        server.stdin.flush()
        assert server.wait(timeout=5) == 0


with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    (root / "hello.txt").write_text("Hello")
    assert "1 files" in session("directory-watcher", "refresh\nlist\n", root)
    (root / "events").write_text("alpha\nbeta\n")
    assert "lines=2" in session("log-monitor", "counts\ntail\n", root / "events")
    assert "attempts=2" in session("job-worker", "pause\nenqueue fail once\nstep\nretry 1\nstep\n", root / "queue")
    (root / "settings").write_text("message=hello\nintervalMs=200\n")
    assert 'message="ready"' in session("config-service", "validate\nreload\nrestore\n", root / "settings")
    assert "took lamp" in session("repl-theory", "take lamp\nlook\n")
    http_server("static-server", root)
    http_server("scotty-console", root)
    brick()
    if sys.platform.startswith("linux"):
        gloss()

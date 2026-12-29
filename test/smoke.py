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


def signals():
    name = "signal-console"
    plain = sp.check_output([binary(name), "plain"], text=True, timeout=10)
    assert plain.strip() == "(16.0,22.0)", plain
    out = session(name, "run 2\nconsult 1 5\nrun 2\nnext\nreturn 3 7.25\nnext\n"
                        "return 4 7.25\nreturn 4 True\nnext\n")
    assert "error: next request is #1" in out and "error: invalid output" in out
    assert "#3 A physics.impulse 5" in out and '#4 A accept "7.25"' in out
    assert "physics.velocity" not in out and "finished" in out
    assert "velocities (A,B) = (Right 17.25,Right 22.0)" in out
    closed = sp.check_output([binary(name)], input="consult 1 5\n", text=True, timeout=10)
    assert "(Left ServerExited,Left ServerExited)" in closed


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


def watcher(root):
    # Redirected scripts never gain a shell. Exercise the nested loop on a PTY.
    out = session("directory-watcher", ":shell\nrefresh\nlist\n", root)
    assert "error: :shell requires a terminal" in out and "1 file\n" in out
    master, slave = pty.openpty()
    try:
        with running([binary("directory-watcher"), root], stdin=slave, stdout=slave,
                     stderr=slave) as proc:
            def send(line, prompt=b"> "):
                os.write(master, line.encode() + b"\r")
                return expect(master, prompt)

            expect(master, b"> ")
            assert b"0 files" in send("exclude hello.txt")
            send(":shell", b"watch$ ")
            assert b"error: shell exit 7" in send("exit 7", b"watch$ ")
            send("printf 'two  words' | cat > 'new file'", b"watch$ ")
            assert (root / "new file").read_text() == "two  words"
            assert b"1 file\r\n" in send("exit")
            assert b"- hello.txt\r\n+ new file" in send("changes")
            assert b"hello.txt" in send("excluded")
            send(":shell", b"watch$ ")
            assert b"1 file\r\n" in send(":quit")
            assert b"2 files" in send("include hello.txt")
            os.write(master, b":quit\r")
            expect(master, b"bye")
            assert proc.wait(timeout=5) == 0
            print("directory-watcher nested shell, failure recovery, quoting and return")
    finally:
        os.close(master)
        os.close(slave)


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
    watcher(root)
    (root / "events").write_text("alpha\nbeta\n")
    assert "lines=2" in session("log-monitor", "counts\ntail\n", root / "events")
    assert "attempts=2" in session("job-worker", "pause\nenqueue fail once\nstep\nretry 1\nstep\n", root / "queue")
    (root / "settings").write_text("message=hello\nintervalMs=200\n")
    assert 'message="ready"' in session("config-service", "validate\nreload\nrestore\n", root / "settings")
    assert "took lamp" in session("repl-theory", "take lamp\nlook\n")
    signals()
    http_server("static-server", root)
    http_server("scotty-console", root)
    brick()
    if sys.platform.startswith("linux"):
        gloss()

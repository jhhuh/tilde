"""Record the installed examples from isolated PTYs. Run under nix develop .#demos."""
import argparse
import codecs
from concurrent.futures import ThreadPoolExecutor
import contextlib
import errno
import json
import os
from pathlib import Path
import pty
import re
import select
import shlex
import socket
import subprocess as sp
import tempfile
import termios
import threading
import time

import pyte


COLS = 80
ROWS = 24
TERM = "xterm-256color"
ESC = "\033["
RESET = ESC + "0m"
FRAME_MS = 50  # Gloss advances the simulation at 20 Hz.


def color(code, text):
    return f"{ESC}{code}m{text}{RESET}"


def stream(fd, until, timeout=10):
    # Linux reports EIO when the slave closes. Other systems return EOF.
    end = time.monotonic() + timeout
    output = bytearray()
    while True:
        remaining = end - time.monotonic()
        if remaining <= 0 or not select.select([fd], [], [], remaining)[0]:
            raise TimeoutError((until, bytes(output[-200:])))
        try:
            chunk = os.read(fd, 65536)
        except OSError as exc:
            if exc.errno != errno.EIO:
                raise
            chunk = b""
        if not chunk:
            if until:
                raise RuntimeError(f"Unexpected EOF before {until!r}: {output[-300:]!r}")
            break
        output.extend(chunk)
        if until and output.endswith(until.encode()):
            break
    return output.decode()


@contextlib.contextmanager
def process(argv, directory):
    master, slave = pty.openpty()
    termios.tcsetwinsize(slave, (ROWS, COLS))
    env = dict(os.environ, TERM=TERM, HOME=str(directory), LANG="C.UTF-8")
    try:
        proc = sp.Popen(argv, stdin=slave, stdout=slave, stderr=slave, cwd=directory, env=env)
    finally:
        os.close(slave)
    try:
        yield master
        if proc.wait(timeout=5):
            raise RuntimeError(f"{argv[0]} failed with exit status {proc.returncode}")
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()
        os.close(master)


class Clip:
    """Preserve program output and pace each echoed command for reading."""
    def __init__(self, binaries, directory, title):
        self.binaries = binaries
        self.directory = directory
        self.title = title
        self.events = []
        self.ms = 0
        self.command = None
        self.clock = None
        self.movie = None

    def emit(self, text, delay=0, kind="o"):
        self.ms += delay
        self.events.append([self.ms / 1000, kind, text])

    def note(self, text, delay=500):
        self.emit(text, delay if self.events else 0, "m")

    def type(self, text, ink=96, speed=58, *, enter_at=None):
        keys = [(240, f"{ESC}{ink}m")]
        keys.extend((speed + (40 if char == " " else 0), char) for char in text)
        keys.append((175, RESET + "\r\n"))
        if enter_at is not None:
            start = enter_at - sum(delay for delay, _ in keys)
            if start < self.ms:
                raise ValueError(f"Too late to type {text!r} by {enter_at} ms")
            self.ms = start
        for delay, key in keys:
            self.emit(key, delay)

    def output(self, text, delay=100):
        # Wrap long menus at a separator so a command never breaks in half.
        def menu(match):
            line = match[0]
            split = line.rfind(" | ", 0, 65)
            if len(line) > COLS and split > 0:
                line = line[:split] + "\r\n" + line[split + 1:]
            return color(90, line)

        text = re.sub(r"(?m)^[^\r\n]* \| [^\r\n]*:quit[^\r\n]*", menu, text)
        # Keep terminal output and add emphasis to errors and key results.
        text = re.sub(r"(?m)^error:[^\r\n]+", lambda m: color(91, m[0]), text)
        text = re.sub(r"(?m)^#\d+ [AB] [^\r\n]+", lambda m: color(93, m[0]), text)
        text = re.sub(r"(?m)^watch\$ ", lambda m: color(92, m[0]), text)
        text = re.sub(r"(?m)^(?:velocities |Landed |\(16\.|took lamp|\d+ done )[^\r\n]*",
                      lambda m: color(92, m[0]), text)
        self.emit(text, delay)

    @contextlib.contextmanager
    def start(self, command, *, screen=False, plain=False):
        if self.command is None:
            self.command = command
            self.emit(color(93, "$ ") + color(97, command) + "\r\n")
        else:
            self.emit(color(93, "$ "), 500)
            self.type(command, 97, 45)
        name, *args = shlex.split(command)
        with process([self.binaries / name, *args], self.directory) as fd:
            self.fd = fd
            if not screen:
                self.output(stream(fd, None if plain else "> "), 360)
            yield
            if not (screen or plain):
                self.send(":quit", end=None, delay=1300)

    def send(self, line, contains="", *, end="> ", delay=620, enter_at=None):
        if enter_at is None:
            self.ms += delay
        self.type(line, enter_at=enter_at)
        # During a window capture, submit on the recorded Enter and timestamp
        # the real reply. The other examples can pace their text after the fact.
        if self.clock is not None:
            time.sleep(max(0, self.clock + self.ms / 1000 - time.monotonic()))
        os.write(self.fd, line.encode() + b"\r")
        response = stream(self.fd, end)
        echo = line + "\r\n"
        if not response.startswith(echo) or contains not in response[len(echo):]:
            raise RuntimeError((line, contains, response))
        text = response[len(echo):]
        latency = 100 if self.clock is None else round(1000 * (time.monotonic() - self.clock)) - self.ms
        self.output(text, latency)
        return text

    def shell(self, command, expected="", *, logger=False):
        # Show the second shell at the waiting prompt, then restore the prompt.
        self.emit("\r" + ESC + "2K" + color(93, "$ "), 300)
        self.type(command, 93, 29)
        output = sp.check_output(command, shell=True, cwd=self.directory, text=True,
                                 env=dict(os.environ, HOME=str(self.directory), NO_PROXY="127.0.0.1",
                                          no_proxy="127.0.0.1"), timeout=6)
        if expected not in output:
            raise RuntimeError((command, expected, output))
        if logger:
            # The request logger writes through the server's terminal.
            log = stream(self.fd, "\r\n")
            while select.select([self.fd], [], [], .15)[0]:
                log += stream(self.fd, "\r\n")
            self.output(log)
        if output:
            self.output(output.rstrip("\n").replace("\n", "\r\n") + "\r\n")
        self.emit("> ", 180)

    def save(self, file):
        self.emit(RESET, 1800)
        if self.movie:
            # Keep the last landed frame through :quit and the closing pause.
            self.ms += -self.ms % FRAME_MS
            self.events[-1][0] = self.ms / 1000
            sp.run(["ffmpeg", "-v", "error", "-y", "-i", self.movie,
                    "-vf", "tpad=stop_mode=clone:stop=-1", "-frames:v", str(self.ms // FRAME_MS),
                    "-an", "-c:v", "libvpx-vp9", "-pix_fmt", "yuv420p", "-lossless", "1",
                    "-g", "60", "-threads", "4", "-row-mt", "1", "-speed", "3",
                    file.with_suffix(".webm")], check=True)
        header = dict(version=2, width=COLS, height=ROWS, duration=self.ms / 1000,
                      title=self.title, command=self.command, env={"TERM": TERM})
        text = "".join(json.dumps(x, ensure_ascii=False, separators=(",", ":")) + "\n"
                       for x in [header, *self.events])
        file.write_text(text)
        print(f"{file.name:32} {self.ms / 1000:5.1f}s  {len(text):7} bytes", flush=True)


def standalone(c):
    c.note("The console owns this world. Its clock stays at zero.")
    with c.start("repl-theory standalone"):
        c.send("look", 'here=["lamp"]')
        c.send("take sword", "no sword here")
        c.note("A failed command rolls back. The lamp is still here.")
        c.send("look", "moves=0")
        c.send("take lamp", "took lamp")
        c.note("The lamp moves into the bag in one successful turn.")
        c.send("look", 'moves=1 here=[] bag=["lamp"]')


def ticking(c):
    c.note("This world ticks on its own thread. Watch the value of t.")
    with c.start("repl-theory"):
        time.sleep(.5)
        before = c.send("look", "t=")
        c.note("A backslash lets one command span two lines.")
        time.sleep(1)
        c.send("take " + chr(92), end="... ")
        time.sleep(.7)
        c.send("lamp", "took lamp")
        c.note("Time advances while the console waits for another command.")
        time.sleep(1.4)
        after = c.send("look", 'bag=["lamp"]')
        def clock(text):
            return int(re.search(r"t=(\d+)", text)[1])
        assert clock(after) > clock(before)


def log(c):
    (c.directory / "events.log").write_text("INFO connected\nINFO listening\n")
    c.note("The monitor follows complete lines as the file grows.")
    with c.start("log-monitor events.log"):
        c.send("tail", "INFO listening")
        c.send("filter ERROR", 'filter="ERROR"')
        c.send("pause", "paused")
        c.note("A second shell appends two lines while the reader is paused.")
        c.shell(r"printf 'INFO ready\nERROR disk full\n' >> events.log")
        c.send("resume", "following")
        time.sleep(.6)
        c.note("Both lines count. Only the error passes the filter.")
        c.send("counts", "lines=4 matched=1")
        c.send("tail", "ERROR disk full")


def jobs(c):
    c.note("Pause the SQLite worker to run one job at a time.")
    with c.start("job-worker jobs.sqlite"):
        c.send("pause", "paused")
        c.send("enqueue fail once", "queued 1")
        c.send("step", "failed attempts=1")
        c.note("The first attempt failed. Retry the same row.")
        c.send("retry 1", "ok")
        c.send("step", 'done attempts=2 "fail once" => 2')
    c.note("Reopen the database. The completed job survived the restart.", 1000)
    with c.start("job-worker jobs.sqlite"):
        c.send("list", "1 done attempts=2")


def watch(c):
    tree = c.directory / "project"
    (tree / "build").mkdir(parents=True)
    (tree / "build" / "app.o").write_text("object")
    (tree / "notes.txt").write_text("first\n")
    c.note("The watcher starts with two files in its index.")
    with c.start("directory-watcher project"):
        c.send("list", "build/app.o")
        c.send("exclude build", "1 file\r\n")
        c.note("The :shell command starts a second console inside the watcher.")
        c.send(":shell", "Shell in project", end="watch$ ")
        c.note("At watch$ each line runs in the watched directory.", 1200)
        c.send("echo second >> notes.txt", end="watch$ ")
        c.send("cat notes.txt", "first\r\nsecond", end="watch$ ")
        c.note("Exit the inner loop. The watcher remembers both changes.")
        c.send("exit", "1 file\r\n")
        c.send("changes", "- build/app.o\r\n~ notes.txt")
        c.note("Including the build directory returns its file to the index.")
        c.send("include build", "2 files")
        c.send("list", "build/app.o")


def config(c):
    (c.directory / "service.conf").write_text("message=online\nintervalMs=250\n")
    c.note("Validate a candidate before replacing the active settings.")
    with c.start("config-service service.conf"):
        c.send("validate", 'message="online"')
        c.send("reload", "intervalMs=250")
        time.sleep(1.2)
        c.send("status", 'last="online"')
        c.note("A second shell writes an interval below the minimum of 100 ms.")
        c.shell(r"printf 'message=fast\nintervalMs=99\n' > service.conf")
        c.send("reload", "error: expected message")
        c.note("The rejected reload leaves the previous configuration intact.")
        c.send("restore", 'message="ready" intervalMs=1000')


def signals(c):
    c.note("A and B pause at the same function. Each call has its own ID.")
    with c.start("signal-console"):
        c.send("consult 1 5", "ok")
        c.note("A asks again with input 5. B was already waiting, so B goes first.")
        c.send("run 2", "ok")
        c.send("next", "#3 A physics.impulse 5")
        c.note("Supply the result directly. The handler asks for approval.")
        c.send("return 3 7.25", "ok")
        c.send("next", '#4 A accept "7.25"')
        c.send("return 4 7.25", "error: invalid output")
        c.note("Approval takes a Bool. True lets A resume and add ten.")
        c.send("return 4 True", "ok")
        c.send("next", "finished")
    c.note("With the probes disabled, the same calculation runs uninterrupted.", 1600)
    with c.start("signal-console plain", plain=True):
        pass
    assert "(16.0,22.0)" in c.events[-1][2]


def port():
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def listening(number):
    # A TCP readiness probe leaves HTTP counts untouched.
    for _ in range(100):
        try:
            with socket.create_connection(("127.0.0.1", number), timeout=.2):
                return
        except ConnectionRefusedError:
            time.sleep(.05)
    raise TimeoutError(number)


def static(c):
    root = c.directory / "public"
    root.mkdir()
    (root / "hello.txt").write_text("Hello from Warp\n")
    p = port()
    get = f"curl -sS -w 'HTTP %{{http_code}}\\n' 127.0.0.1:{p}/hello.txt"
    c.note("A second terminal requests the same file three times.")
    with c.start(f"static-server -q -d public -p {p}"):
        listening(p)
        c.shell(get, "Hello from Warp\nHTTP 200")
        c.note("Maintenance mode changes the next HTTP response.")
        c.send("maintenance", "ok")
        c.shell(get, "maintenance\nHTTP 503")
        c.note("Resume file service. The request count includes the rejected visit.")
        c.send("resume", "ok")
        c.shell(get, "Hello from Warp\nHTTP 200")
        c.send("status", "requests=3 maintenance=False")


def scotty(c):
    p = port()
    c.note("Set a shared counter through the console.")
    with c.start(f"scotty-console {p}"):
        listening(p)
        c.send("set 7", "ok")
        c.note("An HTTP client adds two and follows the redirect to read back 9.")
        c.shell(f"curl -sSL 127.0.0.1:{p}/plustwo", "9", logger=True)
        c.send("status", "9")
        c.note("Add three from the console. The HTTP client sees the same 12.")
        c.send("add 3", "ok")
        c.shell(f"curl -sS 127.0.0.1:{p}/", "12", logger=True)


def capture_window(display, region, start, stop, path):
    """Sample the actual window against the same monotonic clock as the PTY."""
    import mss

    size = f"{region['width']}x{region['height']}"
    encode = ["ffmpeg", "-v", "error", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", size,
              "-framerate", str(1000 // FRAME_MS), "-i", "pipe:0", "-c:v", "ffv1", path]
    with mss.mss(display=display) as screen, sp.Popen(encode, stdin=sp.PIPE) as writer:
        frame = 0
        while not stop.wait(start + frame * FRAME_MS / 1000 - time.monotonic()):
            writer.stdin.write(screen.grab(region).raw)
            frame += 1
        writer.stdin.close()
        if writer.wait(timeout=10):
            raise RuntimeError("Gloss video capture failed")


@contextlib.contextmanager
def filming(c):
    geometry = sp.check_output(["xdotool", "search", "--sync", "--onlyvisible", "--name",
                                "^Relay 07$", "getwindowgeometry", "--shell"], text=True, timeout=10)
    bounds = dict(line.split("=") for line in geometry.splitlines())
    region = dict(left=int(bounds["X"]), top=int(bounds["Y"]),
                  width=int(bounds["WIDTH"]), height=int(bounds["HEIGHT"]))
    c.movie = c.directory / "window.mkv"
    stop = threading.Event()
    with ThreadPoolExecutor(max_workers=1) as pool:
        c.clock = time.monotonic() + .25
        capture = pool.submit(capture_window, os.environ["DISPLAY"], region, c.clock, stop, c.movie)
        try:
            yield
        finally:
            stop.set()
            c.clock = None
            capture.result()


def gloss(c):
    c.note("The Gloss window checks for commands even while the ship is paused.")
    with sp.Popen(["Xvfb", "-displayfd", "1", "-screen", "0", "1100x700x24", "-nolisten", "tcp"],
                  stdout=sp.PIPE) as display:
        try:
            number = int(display.stdout.readline())
            os.environ.update(DISPLAY=f":{number}", LIBGL_ALWAYS_SOFTWARE="1")
            with c.start("gloss-game"), filming(c):
                c.send("status", "Paused  #0")
                c.note("Switch off gravity and set a level course above the rocks.")
                c.send("gravity 0", "ok")
                c.send("velocity 8 0", "ok")
                c.send("resume", "ok")
                launched = c.ms
                c.note("The ship keeps flying while the terminal requests its position.", 0)
                c.send("status", "Flying", delay=1400)
                # Fly 38 m at 8 m/s. The pad runs from x = 42 to x = 52.
                c.send("pause", "ok", enter_at=launched + 4750)
                position = c.send("status", "Paused")
                assert 45.5 < float(re.search(r"x([0-9.]+)", position)[1]) <= 52, position
                c.note("Above the pad, step 220 frames to six metres above the ground.")
                c.send("velocity 0 -1", "ok")
                c.send("step 220", "ok")
                c.send("status", "y6.0")
                c.note("Resume for the last six metres. Watch the ship descend at 1 m/s.")
                c.send("resume", "ok")
                c.send("status", "Flying", delay=1800)
                c.note("The window and terminal report the same soft landing.", 3700)
                c.send("status", "Landed")
        finally:
            display.terminate()


def brick(c):
    # Capture the actual Vty redraws and time the pause from displayed position.
    c.note("Open the embedded console with : and set up a level crossing.")
    with c.start("brick-game", screen=True):
        screen = pyte.Screen(COLS, ROWS)
        terminal = pyte.ByteStream(screen)
        decode = codecs.getincrementaldecoder("utf-8")()
        c.ms += 350
        last = time.monotonic()

        def read_for(seconds, until=None):
            nonlocal last
            end = time.monotonic() + seconds
            while (left := end - time.monotonic()) > 0:
                if not select.select([c.fd], [], [], left)[0]:
                    break
                chunk = os.read(c.fd, 65536)
                if not chunk:
                    raise RuntimeError("Brick exited during flight")
                terminal.feed(chunk)
                # Keep the game board on the last frame instead of restoring
                # the surrounding shell's alternate screen.
                frame = chunk.replace(b"\033[?1049h", b"").replace(b"\033[22;0;0t", b"")
                now = time.monotonic()
                c.emit(decode.decode(frame), round(1000 * (now - last)))
                last = now
                if until and re.search(until, "\n".join(screen.display)):
                    return
            if until:
                raise TimeoutError((until, screen.display))

        def type_keys(keys):
            for key in keys:
                os.write(c.fd, key.encode())
                read_for(.085 if key != "\r" else .32)

        read_for(5, "RELAY 07")
        read_for(.7)
        type_keys(":gravity 0\r:velocity 8 0\r")
        c.note("Space launches the ship. The simulation keeps running as you type.", 0)
        os.write(c.fd, b" ")
        read_for(6, r"Flying .*x3[34]\.")
        type_keys(":pause")
        read_for(4, r"Flying .*x4[78]\.")
        type_keys("\r")
        assert re.search(r"Paused .*x4[789]\.", "\n".join(screen.display))
        c.note("Hold above the pad, set a gentle descent and step 300 frames.", 0)
        type_keys(":velocity 0 -1\r:step 300\r")
        assert "y2.0" in "\n".join(screen.display), screen.display
        c.note("Resume for the final two metres and watch the landing.", 0)
        os.write(c.fd, b" ")
        read_for(6, "Landed")
        os.write(c.fd, b"q")
        stream(c.fd, None)
        c.emit(ESC + "?25h", 1400)


SESSIONS = [
    ("standalone", "Standalone world", standalone),
    ("ticking", "Ticking world", ticking),
    ("log-monitor", "Live log monitor", log),
    ("job-worker", "SQLite worker", jobs),
    ("directory-watcher", "Directory watcher", watch),
    ("config-service", "Live configuration", config),
    ("gloss-game", "Gloss flight", gloss),
    ("brick-game", "Brick lander", brick),
    ("static-server", "Static server", static),
    ("scotty-console", "Scotty counter", scotty),
    ("signal-console", "Nested signals", signals),
]


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--bin", type=Path, default=Path("result/bin"))
    cli.add_argument("--out", type=Path, default=Path("docs/demos"))
    cli.add_argument("names", nargs="*", help="optional session names")
    args = cli.parse_args()
    if set(args.names) - {s[0] for s in SESSIONS}:
        cli.error("unknown demo")
    args.out.mkdir(parents=True, exist_ok=True)
    for i, (name, title, record) in enumerate(SESSIONS, 1):
        if not args.names or name in args.names:
            with tempfile.TemporaryDirectory() as tmp:
                c = Clip(args.bin.resolve(), Path(tmp), title)
                record(c)
                c.save(args.out / f"{i:02}-{name}.cast")


if __name__ == "__main__":
    main()

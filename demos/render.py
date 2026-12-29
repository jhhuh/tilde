"""Turn local asciicast v2 recordings into script-free SVGs and an offline gallery."""
import argparse
import base64
from html import escape, unescape
from io import BytesIO
from itertools import groupby
import json
from pathlib import Path
import re
import subprocess as sp
from textwrap import dedent
from xml.etree import ElementTree

import pyte
from PIL import Image
from pygments import highlight
from pygments.formatters import HtmlFormatter
from pygments.lexers import HaskellLexer


# The presentation follows the last 18 occupied rows of the actual 80x24 PTY.
LINES, STEP, CELL = 18, 24, 11
PALETTE = {
    "default": "#dce3e7", "brightwhite": "#ffffff", "white": "#dce3e7",
    "brightcyan": "#73e0da", "cyan": "#73e0da", "brightblack": "#93a1ae",
    "brightgreen": "#a9e596", "green": "#a9e596", "brightred": "#ff907f",
    "brightbrown": "#ffbf7f", "brown": "#ffbf7f", "blue": "#829ae0",
}
ANSI = {"default": 0, "brightwhite": 97, "white": 37, "brightcyan": 96,
        "cyan": 36, "brightblack": 90, "brightgreen": 92, "green": 32,
        "brightred": 91, "brightbrown": 93, "brown": 33, "blue": 34}
CSI = "\033["


def row(screen, index):
    cells = [screen.buffer[index][x] for x in range(screen.columns)]
    while cells and cells[-1].data == " ":
        cells.pop()
    pieces, terminal = [], []
    for fg, group in groupby(cells, lambda c: c.fg):
        # SVG image decoders can collapse whitespace across tspan boundaries.
        raw = "".join(c.data for c in group)
        text = escape(raw, quote=False).replace(" ", "\u00a0")
        pieces.append(text if fg == "default" else f'<tspan fill="{PALETTE[fg]}">{text}</tspan>')
        terminal.append(f"{CSI}{ANSI[fg]}m{raw}")
    if not pieces:
        return "", ""
    vector = (f'<text x="0" y="18" textLength="{len(cells) * CELL}" lengthAdjust="spacingAndGlyphs">'
              + "".join(pieces) + '</text>')
    return vector, "".join(terminal)


def change(track, time, value):
    if track and track[-1][0] == time:
        track.pop()
    if not track or track[-1][1] != value:
        track.append((time, value))


def decode(header, events, tour, offset, label, rows):
    screen = pyte.Screen(header["width"], header["height"])
    stream = pyte.Stream(screen)
    lines = [[(0, "")] for _ in range(rows)]
    cursor, captions, compact = [], [], []
    cached = [("", "")] * screen.lines
    previous = [""] * LINES
    def emit(t, kind, content):
        tour.append([round(offset + t, 3), kind, content])

    emit(0, "o", f"{CSI}0m{CSI}?25l{CSI}H{CSI}2J{CSI}1;2H{CSI}93m{label}    "
                 f"{CSI}1;97m{header['title']}{CSI}0m{CSI}2;2H{CSI}90m{'─' * 78}{CSI}0m")
    for when, kind, text in events:
        if kind == "m":
            captions.append((when, text))
            emit(when, "m", text)
            emit(when, "o", f"{CSI}23;2H{CSI}2K{CSI}93m~ {text}{CSI}0m")
            continue
        stream.feed(text)
        for i in screen.dirty:
            cached[i] = row(screen, i)
        screen.dirty.clear()
        # A full-screen program such as Brick can move the cursor upwards.
        bottom = max((i for i, (line, _) in enumerate(cached) if line), default=0)
        # The terminal-only tour always has 18 rows. The illustrated window
        # recording puts a shorter terminal immediately below the flight.
        start = max(0, bottom + 1 - rows)
        for y, track in enumerate(lines):
            change(track, when, cached[start + y][0])
        tour_start = max(0, bottom + 1 - LINES)
        updates = []
        for y in range(LINES):
            _, raw = cached[tour_start + y]
            if raw != previous[y]:
                updates.append(f"{CSI}{y + 4};1H{CSI}2K{raw}{CSI}0m")
                previous[y] = raw
                if header["command"] != "brick-game":
                    compact.append((when, y, re.sub(r"\033\[\d+m", "", raw)))
        x, y = screen.cursor.x, screen.cursor.y - start
        hide = screen.cursor.hidden or x >= screen.columns or not x or not 0 <= y < rows
        change(cursor, when, "-200 0" if hide else f"{x * CELL} {y * STEP}")
        if updates:
            emit(when, "o", f"{CSI}?25l" + "".join(updates))
    return lines, cursor, captions, compact, "\n".join(s.rstrip() for s in screen.display).strip()


def move(track, duration):
    """Animate a strip of text with one discrete transform per terminal row."""
    if len(track) == 1:
        return f'<g transform="translate({track[0][1]})">'
    times = ";".join(f"{t / duration:.7f}" for t, _ in track)
    offsets = ";".join(pos for _, pos in track)
    return (f'<g><animateTransform attributeName="transform" type="translate" calcMode="discrete" '
            f'keyTimes="{times}" values="{offsets}" dur="{duration}s" repeatCount="indefinite"/>')


def strip(track, y, duration, height=STEP):
    values = {}
    offsets = []
    for t, text in track:
        idx = values.setdefault(text, len(values))
        offsets.append((t, f"0 {-idx * height}"))
    if list(values) == [""]:
        return ""
    body = "".join(f'<g transform="translate(0 {i * height})">{line}</g>'
                   for line, i in values.items() if line)
    return (f'<g transform="translate(0 {y})" clip-path="url(#strip{height})">'
            + move(offsets, duration) + body + "</g></g>")


def frame(header, body, height=612):
    title = escape(header["title"])
    image = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 960 {height}" width="960" height="{height}" role="img" aria-label="{title}">
<title>{title}</title>
<rect width="960" height="{height}" rx="14" fill="#12171e"/>
{body}
</svg>'''
    ElementTree.fromstring(image)
    return image


def terminal(header, events, number, count, tour, offset, rows):
    duration = header["duration"]
    label = f"{number:02} / {count:02}"
    lines, cursor, captions, compact, transcript = decode(header, events, tour, offset, label, rows)
    divider = 100 + rows * STEP
    title = escape(header["title"])
    animated = "".join(strip(line, i * STEP, duration) for i, line in enumerate(lines))
    still = "".join(f'<g transform="translate(0 {i * STEP})">{line[-1][1]}</g>'
                    for i, line in enumerate(lines) if line[-1][1])
    notes = [(t, f'<text x="0" y="25">{escape(note)}</text>') for t, note in captions]
    image = f'''<desc>{escape(transcript)}</desc>
<defs>
  <clipPath id="strip24"><rect width="884" height="24"/></clipPath>
  <clipPath id="strip36"><rect width="884" height="36"/></clipPath>
</defs>
<style>
.still{{display:none}}
@media (prefers-reduced-motion:reduce){{svg:not(.managed) .moving{{display:none}}svg:not(.managed) .still{{display:inline}}}}
</style>
<path d="M0 62H960 M0 {divider}H960" stroke="#2d3540"/>
<g font-family="system-ui, DejaVu Sans, sans-serif" fill="#f0f4f6">
<path d="M36 23l9 8-9 8m15 0h12" fill="none" stroke="#ff9f6e" stroke-width="3.6" stroke-linejoin="round" stroke-linecap="round"/>
<text x="81" y="39" font-size="22" font-weight="650">{title}</text>
<text x="922" y="37" font-size="15" text-anchor="end" letter-spacing="2" fill="#a5b2c1">SESSION  {number:02} / {count:02}</text>
<g transform="translate(36 {divider + 22})" font-size="20" fill="#ede7dc">
  <path d="M0 18h7l5-8 7 16 5-8h7" fill="none" stroke="#ff9f6e" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/>
  <g transform="translate(46 0)"><g class="moving">{strip(notes, 0, duration, 36)}</g><g class="still">{notes[-1][1]}</g></g>
</g></g>
<g transform="translate(40 81)" fill="{PALETTE["default"]}" font-family="DejaVu Sans Mono, Liberation Mono, Consolas, monospace" font-size="18.24" xml:space="preserve" style="font-variant-ligatures:none;white-space:pre">
<g class="moving">{animated}{move(cursor, duration)}<rect y="3" width="9" height="17" fill="#ff9f6e"/></g></g>
<g class="still">{still}</g>
</g>
<rect x="36" y="{divider - 2}" height="3" width="0" fill="#ff9f6e" class="moving progress">
  <animate attributeName="width" from="0" to="888" dur="{duration}s" repeatCount="indefinite"/>
</rect>'''
    return image, divider + 80, captions, compact, transcript


def png(image):
    data = BytesIO()
    image.save(data, format="PNG", optimize=True)
    encoded = base64.b64encode(data.getvalue()).decode("ascii")
    return f'<image width="{image.width}" height="{image.height}" href="data:image/png;base64,{encoded}"/>'


def window_animation(path, duration):
    """Give a script-free Markdown image the same captured frames and clock.

    Deduplicate small rectangles across frames. Only the moving ship and
    telemetry need animated strips, instead of hundreds of whole screenshots.
    """
    probe = json.loads(sp.check_output(["ffprobe", "-v", "error", "-show_streams", "-show_format",
                                         "-of", "json", path]))
    stream, = probe["streams"]
    if (stream["codec_name"], stream["width"], stream["height"], stream["avg_frame_rate"]) != (
            "vp9", 960, 520, "20/1") or float(probe["format"]["duration"]) != duration:
        raise ValueError(f"{path}: expected a 960×520, 20 fps VP9 video lasting {duration} seconds")
    # A half-row offset keeps the title, telemetry and level flight inside
    # separate rows. A scaled image then has no seams across the lettering.
    w, h = 60, 40
    tiles = {(x, y): ([], {}) for y in range(-h // 2, 520, h) for x in range(0, 960, w)}
    command = ["ffmpeg", "-v", "error", "-i", path, "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    with sp.Popen(command, stdout=sp.PIPE) as decoder:
        for i in range(round(duration * 20)):
            still = Image.frombytes("RGB", (960, 520), decoder.stdout.read(960 * 520 * 3))
            for (x, y), (track, images) in tiles.items():
                pixels = still.crop((x, y, x + w, y + h)).tobytes()
                index = images.setdefault(pixels, len(images))
                change(track, i / 20, f"0 {-index * h}")
        if decoder.stdout.read(1) or decoder.wait():
            raise ValueError(f"{path}: video frame count does not match the cast")
    # The landing stays visible when the reader requests reduced motion.
    tile = f"tile-{path.stem}"
    layers = [f'<clipPath id="{tile}"><rect width="{w}" height="{h}"/></clipPath>', png(still)]
    for (x, y), (track, images) in tiles.items():
        if len(images) > 1:
            strip = Image.frombytes("RGB", (w, h * len(images)), b"".join(images))
            layers.append(f'<g class="moving" transform="translate({x} {y})" clip-path="url(#{tile})">'
                          + move(track, duration) + png(strip) + "</g></g>")
    return '<g aria-label="Recorded Gloss window">' + "".join(layers) + '</g>'


def snippet(sources, label, path, prefix, count):
    """Anchor on a unique line prefix so unrelated edits can move the excerpt."""
    lines = sources[path].splitlines()
    starts = [i for i, line in enumerate(lines) if line.lstrip().startswith(prefix)]
    if len(starts) != 1:
        raise ValueError(f"{path}: expected one line starting with {prefix!r}, found {len(starts)}")
    start, = starts
    end = start + count
    if count < 1 or end > len(lines) or not lines[end - 1].strip():
        raise ValueError(f"{path}: check excerpt at {prefix!r}")
    code = dedent("\n".join(lines[start:end]))
    html = highlight(code, HaskellLexer(), HtmlFormatter(nowrap=True)).rstrip("\n")
    return dict(label=label, path=path, first=start + 1, last=end, html=html)


def illustrated(body, height, header, notes, snippets, focus):
    """Build a single Markdown image. Only the emphasis moves between excerpts."""
    times = ";".join(f"{t / header['duration']:.7f}" for t, _ in notes)

    def emphasis(role, dim):
        values = ";".join("1" if side == role else dim for side in focus)
        return (f'<animate attributeName="opacity" calcMode="discrete" keyTimes="{times}" '
                f'values="{values}" dur="{header["duration"]}s" repeatCount="indefinite"/>')

    panels = []
    for role, source in snippets.items():
        label = escape(source["label"])
        path = escape(source["path"])
        location = f'{path}  L{source["first"]}–{source["last"]}'
        rows = []
        # Pygments produces balanced spans on each line. Preserve the same
        # tokens and spacing in SVG without a script, foreignObject or web font.
        for row_number, line in enumerate(source["html"].splitlines()):
            plain = unescape(re.sub(r"<[^>]*>", "", line))
            spans = line.replace("<span ", "<tspan ").replace("</span>", "</tspan>")
            spans = re.sub(r"(?<=>)[^<]+", lambda m: m[0].replace(" ", "\u00a0"), spans)
            length = min(880, len(plain) * 9.8)
            rows.append(f'<text x="40" y="{70 + 23 * row_number}" textLength="{length:.1f}" '
                        f'lengthAdjust="spacingAndGlyphs">{spans}</text>')
        panels.append(f'''<g transform="translate(0 {height})" class="excerpt" data-role="{escape(role)}" font-family="system-ui, DejaVu Sans, sans-serif">
<path d="M0 0H960" stroke="#303944"/>
<circle class="marker" cx="23" cy="28" r="5" fill="#ff9f6e">{emphasis(role, "0")}</circle>
<g class="sample">{emphasis(role, ".72")}
<text x="40" y="34" font-size="17" font-weight="650" fill="#ffb388">{label}</text>
<text x="920" y="34" text-anchor="end" font-size="15" fill="#b7c6d4" font-family="monospace">{location}</text>
<g font-family="DejaVu Sans Mono, Liberation Mono, Consolas, monospace" font-size="16.25" fill="#dce3e7"
   xml:space="preserve" style="font-variant-ligatures:none;white-space:pre">{"".join(rows)}</g>
</g></g>''')
        height += 76 + 23 * (source["last"] - source["first"] + 1)
    style = '''<style>
.kt,.nc,.nn,.nb{fill:#83ddd9} .k,.kr,.ow,.o,.cp{fill:#ffb388}
.s,.sc,.mi,.mf{fill:#bbe399} .nf{fill:#a7c9ff} .c1,.cm{fill:#a0acb9}
@media (prefers-reduced-motion:reduce){.sample{opacity:1!important} .marker{display:none}}
</style>'''
    # The recording and all source panels share one SVG timeline.
    return frame(header, "\n".join([body, style, *panels]), height)


def gallery_entry(clip):
    """Share the introduction and source links with the offline player."""
    stem = clip["id"]
    number, name = stem.split("-", 1)
    module = "../../" + clip["snippets"]["app"]["path"]
    sections = [f'## {number} · {clip["headline"]}', clip["about"],
                f'**Motivation** · {clip["motivation"]}', f'**Why it matters** · {clip["lesson"]}']
    if clip["reference"]:
        kind, label, url = clip["reference"]
        reference = f"{kind} · [{label}]({url})"
        if kind == "Original app":
            reference += f" · [Console adaptation]({module})"
        sections.append(reference)
    subject = clip["title"] + (" window and terminal" if clip["video"] else "")
    sections.append(f'![{subject} with synchronized Haskell excerpts]({stem}.svg)')
    links = [f"[Implementation]({module})" if name in ("standalone", "ticking")
             else f"[Walkthrough](../apps/{name}.md)", f"[Open in player](index.html#{stem})",
             f"[Terminal recording]({stem}.cast)"]
    if clip["video"]:
        links.append(f"[Window video]({stem}.webm)")
    return "\n\n".join([*sections, " · ".join(links)])


def render(directory, check, root):
    def save(path, contents):
        if check:
            if not path.exists() or path.read_text() != contents:
                raise SystemExit(f"Outdated {path}. Run demos/render.py again.")
        else:
            path.write_text(contents)

    files = sorted(directory.glob("[0-9][0-9]-*.cast"))
    if len(files) != 11:
        raise ValueError("Expected both World modes, eight integrations and the signal console")
    guide = json.loads(Path(__file__).with_name("guide.json").read_text())
    if set(guide) != {file.stem for file in files}:
        raise ValueError("Expected a guide entry for each recording")
    # Keep each module available offline, including when several excerpts use it.
    sources = {path: (root / path).read_text() for path in sorted({
        spec[1] for chapter in guide.values() for spec in chapter["snippets"].values()
    })}
    notices = "\n\n".join(f"{path.relative_to(root)}\n\n{path.read_text()}"
                          for path in sorted((root / "upstream").glob("*.LICENSE")))
    clips, tour, offset = [], [], 0
    for number, file in enumerate(files, 1):
        raw = file.read_text()
        header, *events = map(json.loads, raw.splitlines())
        assert header["version"] == 2 and header["width"] == 80 and header["height"] == 24
        assert events[0][0:2] == [0, "m"] and events[-1][0] == header["duration"]
        assert all(0 <= a[0] <= b[0] and a[1] in ("m", "o") for a, b in zip(events, events[1:]))
        chapter = guide[file.stem]
        video = file.with_suffix(".webm") if chapter.get("video") else None
        body, height, notes, compact, transcript = terminal(
            header, events, number, len(files), tour, offset, 7 if video else LINES)
        snippets = {role: snippet(sources, *spec) for role, spec in chapter["snippets"].items()}
        focus = chapter["focus"]
        intro = {key: chapter[key].strip() for key in ("headline", "about", "motivation", "lesson")}
        if not all(intro.values()) or not {"app", "console"} <= snippets.keys():
            raise ValueError(f"{file.stem}: include a complete introduction, main app and console")
        if any(text.count("`") % 2 for text in intro.values()):
            raise ValueError(f"{file.stem}: unmatched backtick in introduction")
        if len(notes) != len(focus) or set(focus) != snippets.keys():
            raise ValueError(f"{file.stem}: assign one excerpt per subtitle and use every excerpt")
        reference = chapter.get("reference")
        if reference and (len(reference) != 3 or not reference[2].startswith("https://")):
            raise ValueError(f"{file.stem}: expected a reference type, name and HTTPS URL")
        picture, picture_height, fallback = body, height, None
        if video:
            window = window_animation(video, header["duration"])
            picture = window + f'<g transform="translate(0 520)">{body}</g>'
            picture_height += 520
            fallback = frame(header, window, 520)
        save(file.with_suffix(".svg"), illustrated(picture, picture_height, header, notes, snippets, focus) + "\n")
        # The gallery mounts every terminal in the same document.
        body = body.replace('id="strip', f'id="s{number}-strip').replace('url(#strip', f'url(#s{number}-strip')
        clips.append(dict(id=file.stem, title=header["title"], duration=header["duration"],
                          **intro, reference=reference, snippets=snippets, focus=focus,
                          video=base64.b64encode(video.read_bytes()).decode("ascii") if video else None,
                          fallback=fallback,
                          notes=notes, svg=frame(header, body, height), cast=raw, text=transcript, compact=compact))
        offset = round(offset + header["duration"], 3)
    tour.append([offset, "o", f"{CSI}0m{CSI}24;1H{CSI}?25h"])
    info = dict(version=2, width=80, height=24, duration=offset, title="Tilde · Terminal sessions")
    save(directory / "tour.cast", "".join(json.dumps(x, ensure_ascii=False, separators=(",", ":")) + "\n"
                                         for x in [info, *tour]))
    template = Path(__file__).with_name("player.html").read_text()
    data = json.dumps(dict(recordings=clips, sources=sources, notices=notices), ensure_ascii=False,
                      separators=(",", ":")).replace("<", "\\u003c")
    save(directory / "index.html", template.replace("/*GALLERY*/", data))
    readme = directory / "README.md"
    # A scratch recording directory can contain just the casts and WebM.
    if readme.is_file():
        before, start, rest = readme.read_text().partition("<!-- BEGIN sessions -->")
        _, end, after = rest.partition("<!-- END sessions -->")
        if not start or not end:
            raise ValueError(f"{readme}: missing sessions markers")
        save(readme, "\n\n".join([before + start, *map(gallery_entry, clips), end + after]))
    print(f"{len(clips)} sessions, {sum(len(c['snippets']) for c in clips)} excerpts, {offset:.1f} seconds")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check", action="store_true")
    cli.add_argument("--dir", type=Path, default=Path("docs/demos"))
    cli.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    args = cli.parse_args()
    render(args.dir, args.check, args.root)

"""Check the scrollable player and standalone SVGs in offline Chromium."""
import argparse
import json
from pathlib import Path
import re
import shutil
from textwrap import dedent

from playwright.sync_api import expect, sync_playwright


# Which subtitle actually occupies the clip rectangle? The previous one can
# linger when SMIL rounds an exact key time down.
VISIBLE_SUBTITLE = """svg => {
  const strip = svg.querySelector('[clip-path$="strip36)"]');
  const inverse = strip.getScreenCTM().inverse();
  return [...strip.querySelectorAll('text')].find(t =>
    Math.abs(inverse.multiply(t.getScreenCTM()).f) < 1)?.textContent;
}"""


def check_sources(section):
    result = {}
    for panel in section.locator(".excerpt").all():
        role = panel.get_attribute("data-role")
        assert role and role not in result
        label = panel.locator(".kind").inner_text()
        assert label and panel.get_attribute("aria-label") == label
        assert panel.is_visible() and panel.locator(".copy").is_visible()
        link = panel.locator("a.location")
        path, start, end = re.fullmatch(r"(.+?)\s+L(\d+)–(\d+)", link.inner_text()).groups()
        module = Path(path).read_text()
        assert link.get_attribute("href").startswith("blob:")
        assert link.evaluate("async a => (await fetch(a.href)).text()") == module
        lines = module.splitlines()[int(start)-1:int(end)]
        result[role] = (label, dedent("\n".join(lines)))
        assert panel.locator("code").text_content() == result[role][1]
    assert result["app"][0] == "Main app" and result["console"][0] == "Console"
    return result


def check_reference(section, path, reference):
    link = section.locator("a.reference")
    if path.stem == "02-ticking":
        assert link.inner_text().startswith("Inspiration")
        assert "id-Software/Quake/" in link.get_attribute("href")
    elif path.stem in ("09-static-server", "10-scotty-console"):
        original = ("wai-app-static-3.1.9.1/src/app/warp-static.hs" if "static" in path.stem
                    else "scotty-0.22/src/examples/globalstate.hs")
        assert link.inner_text().startswith("Original app")
        assert link.get_attribute("href") == "https://hackage.haskell.org/package/" + original
    else:
        assert reference is None and link.is_hidden()
        return
    assert link.is_visible() and link.get_attribute("href") == reference[2]


def check_session(page, image, index, path, chapter):
    page.locator("#jump").select_option(path.stem)
    section = page.locator("article").nth(index)
    assert section.get_attribute("id") == path.stem and page.url.endswith("#" + path.stem)
    for key in ("headline", "about", "motivation", "lesson"):
        selector = "h2" if key == "headline" else "." + key
        field = section.locator(".intro " + selector)
        assert field.is_visible() and field.inner_text() == chapter[key].replace("`", "")
    assert section.get_attribute("aria-labelledby") == section.locator("h2").get_attribute("id")
    assert section.locator(".nestedKey").is_visible() == ("directory-watcher" in path.name)
    check_reference(section, path, chapter.get("reference"))
    source = check_sources(section)
    # All snippets must remain the same DOM nodes throughout playback.
    pinned = section.locator(".excerpt code").element_handles()
    svg = section.locator(".stage svg")
    assert svg.evaluate("el => el.animationsPaused()")
    image.goto(path.with_suffix(".svg").as_uri())
    picture = image.locator("svg")
    assert picture.count() == 1
    picture.evaluate("svg => svg.pauseAnimations()")
    assert image.locator(".excerpt").evaluate_all("es => es.map(e => e.dataset.role)") == list(source)
    for role, (label, expected) in source.items():
        panel = image.locator(f'[data-role="{role}"] .sample')
        assert panel.locator("text").first.text_content() == label
        code = panel.locator("g text")
        assert "\n".join(code.all_text_contents()).replace("\u00a0", " ") == expected
    events = map(json.loads, path.read_text().splitlines()[1:])
    notes = [(t, text) for t, kind, text in events if kind == "m"]
    focus = page.evaluate("i => recordings[i].focus", index)
    assert set(focus) == source.keys()
    for (seconds, text), role in zip(notes, focus, strict=True):
        page.evaluate("([i, t]) => sessions[i].seek(t)", [index, seconds])
        if svg.is_visible():
            assert svg.evaluate(VISIBLE_SUBTITLE) == text, (path, seconds)
        else:
            assert section.locator(".caption").is_visible()
        assert section.locator(".caption").text_content() == text
        assert section.locator(".excerpt[aria-current]").get_attribute("data-role") == role
        for node, (name, (_, original)) in zip(pinned, source.items(), strict=True):
            assert node.is_visible() and node.text_content() == original
            opacity = node.evaluate("el => Number(getComputedStyle(el.parentNode).opacity)")
            assert opacity == 1 if name == role else .65 <= opacity < 1
        # Standalone SVG uses the same clock for the terminal and source.
        picture.evaluate("(svg,t) => svg.setCurrentTime(t + .0005)", seconds)
        assert picture.evaluate(VISIBLE_SUBTITLE) == text
        assert image.locator(".marker").evaluate_all("""nodes =>
          nodes.filter(n => Number(getComputedStyle(n).opacity) === 1)
               .map(n => n.parentNode.dataset.role)""") == [role]
    page.evaluate("i => sessions[i].seek(0)", index)
    assert section.locator(".excerpt[aria-current]").get_attribute("data-role") == focus[0]
    page.evaluate("i => sessions[i].seek(recordings[i].duration)", index)
    assert section.locator("input").input_value() == "1000"
    with page.expect_download() as saved:
        section.locator(".save").click()
    assert saved.value.suggested_filename == path.name
    assert saved.value.path().read_bytes() == path.read_bytes()
    if "brick" in path.stem:
        x, column = svg.evaluate("""svg => {
          const ship = [...svg.querySelectorAll('.moving text')].find(t => t.textContent.includes('=A='));
          const column = ship.textContent.indexOf('A');
          return [ship.getStartPositionOfChar(column).x, column];
        }""")
        assert abs(x / 11 - column) < 1
    return len(notes)


def check_video(page, root):
    """Read the ship's actual position at each time the terminal prints it."""
    path = root / "07-gloss-game.cast"
    page.locator("#jump").select_option(path.stem)
    section = page.locator('[id="07-gloss-game"]')
    video = section.locator("video")
    assert video.is_visible() and page.locator("video").count() == 1
    header, *events = map(json.loads, path.read_text().splitlines())
    assert video.evaluate("v => [v.videoWidth, v.videoHeight, v.duration, v.paused]") == [
        960, 520, header["duration"], True]
    states = []
    for when, kind, text in events:
        match = re.search(r"(Paused|Flying|Landed)\s+#\d+\s+x([\d.]+) y([\d.]+)", text)
        if kind != "o" or not match:
            continue
        states.append(match[1])
        page.evaluate("t => active().seek(t)", when)
        page.wait_for_function("() => { const v = document.querySelector('video'); return !v.seeking && v.readyState >= 2 }")
        # The ship is the only white object inside the playfield. App.Gloss
        # maps one metre to 15 pixels. Allow two 50 ms ticks during live flight.
        t, x, y = video.evaluate("""v => {
          const canvas = document.createElement('canvas');
          canvas.width = 960; canvas.height = 520;
          const ctx = canvas.getContext('2d');
          ctx.drawImage(v, 0, 0);
          const data = ctx.getImageData(0, 110, 960, 310).data;
          let sx = 0, sy = 0, n = 0;
          for (let i = 0; i < data.length; i += 4) {
            if (Math.min(data[i], data[i+1], data[i+2]) < 220) continue;
            sx += (i/4) % 960; sy += Math.floor(i/4/960) + 110; n++;
          }
          return [v.currentTime, sx/n, sy/n];
        }""")
        assert abs(t - when) < .001 and abs(x - (30 + 15 * float(match[2]))) < 14, (when, x)
        assert abs(y - (410 - 15 * float(match[3]))) < 5, (when, y)
    assert states == ["Paused", "Flying", "Paused", "Paused", "Flying", "Landed"]
    page.evaluate("active().seek(8)")
    section.locator(".play").click()
    page.wait_for_function("active().position > 8.25")
    page.locator("#speed").select_option("2")
    page.wait_for_function("document.querySelector('video').playbackRate === 2 && active().position > 8.6")
    assert video.evaluate("v => !v.paused && Math.abs(v.currentTime - active().position) < .15")
    section.locator(".play").click()
    assert video.evaluate("v => v.paused && Math.abs(v.currentTime - active().position) < .15")
    with page.expect_download() as saved:
        section.locator(".save-video").click()
    assert saved.value.suggested_filename == path.with_suffix(".webm").name
    assert saved.value.path().read_bytes() == path.with_suffix(".webm").read_bytes()
    # Let the media reach its natural end. The cast must stay on its last
    # line, even when the last video frame arrived between animation ticks.
    page.evaluate("active().seek(recordings[current].duration - .5)")
    section.locator(".play").click()
    page.wait_for_function("!playing && active().ended")
    assert video.evaluate("v => v.ended && v.paused && v.currentTime === v.duration")
    assert section.locator(".compact").inner_text().strip().endswith("bye")
    # Simulate a browser that cannot decode VP9. The same frames must remain
    # seekable offline without resetting the terminal or the selected cue.
    page.evaluate("active().seek(9)")
    video.evaluate("v => { v.src = 'data:video/webm;base64,AA==' }")
    fallback = section.locator("svg.capture")
    expect(fallback).to_be_visible()
    assert fallback.evaluate("svg => svg.animationsPaused() && Math.abs(svg.getCurrentTime() - 9) < .001")
    assert fallback.locator("image").evaluate_all("""nodes => nodes.length > 1 &&
      nodes.every(n => n.getAttribute('href').startsWith('data:image/png;base64,'))""")
    offsets = "svg => [...svg.querySelectorAll('g.moving > g')].map(g => g.getCTM().f)"
    before = fallback.evaluate(offsets)
    page.evaluate("active().seek(18)")
    assert fallback.evaluate(offsets) != before
    assert section.locator(".excerpt[aria-current]").get_attribute("data-role") == "step"
    page.evaluate("active().seek(recordings[current].duration)")
    page.locator("#speed").select_option("1")


def check_layout(page, count):
    for width in (320, 390, 768, 1024, 1239, 1240, 1280, 1366, 1440, 1920):
        page.set_viewport_size({"width": width, "height": 844})
        page.wait_for_function("""() => [...document.querySelectorAll('.screen')].every(el =>
          el.classList.contains('narrow') === (el.classList.contains('paired') || el.clientWidth < 620))""")
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")
        assert page.evaluate("""() => [...document.querySelectorAll('.excerpt pre')].every(el =>
          el.scrollWidth <= el.clientWidth + 1 && el.scrollHeight <= el.clientHeight + 1)"""), width
        assert page.locator(".excerpt code:visible").count() == count
        assert page.locator(".about").first.evaluate("p => parseFloat(getComputedStyle(p).fontSize)") >= (
            18 if width < 768 else 20)
        if width >= 768:
            wrapped = page.locator(".excerpt code > span").evaluate_all("""rows =>
              rows.filter(r => r.offsetHeight > parseFloat(getComputedStyle(r).lineHeight) + 1)
                  .map(r => r.textContent)""")
            assert not wrapped, (width, wrapped)
        if width >= 1240:
            assert page.locator("article").evaluate_all("""nodes => nodes.every(n => {
              const terminal = n.querySelector('.viewer').clientWidth;
              return terminal >= 460 && n.querySelector('aside').clientWidth > terminal;
            })"""), width
        if width == 390:
            assert page.locator(".compact:visible").count() == 10
            assert page.locator(".stage:visible").count() == 1
            for section in page.locator("article").all():
                if section.locator(".compact").is_visible():
                    suffix = "(16.0,22.0)" if "signal" in section.get_attribute("id") else "bye"
                    assert section.locator(".compact").inner_text().strip().endswith(suffix)
    page.set_viewport_size({"width": 1280, "height": 720})
    page.wait_for_function("document.querySelector('.screen').classList.contains('narrow')")
    # Sticky players move within their articles. Measure where a jump lands.
    obscured = page.locator("article").evaluate_all("""nodes => nodes.filter(n => {
      n.scrollIntoView({block:'start'});
      const bar = n.querySelector('.bar').getBoundingClientRect();
      return bar.top < document.querySelector('header').offsetHeight || bar.bottom > innerHeight;
    }).map(n => n.id)""")
    assert not obscured, obscured


def check_navigation(page, root):
    page.goto((root / "index.html").as_uri() + "#05-directory-watcher")
    page.reload()
    page.wait_for_function("current === 4")
    watcher = page.locator("article").nth(4)
    for button in watcher.locator(".copy").all():
        button.click()
        expect(button.locator("span")).to_have_text(re.compile(r"^(Copied|Selected)$"))
    watcher.locator(".previous").click()
    page.wait_for_function("current === 3")
    page.locator("article").nth(3).locator(".next").click()
    page.wait_for_function("current === 4")
    page.locator("#speed").select_option("2")
    watcher.locator(".play").click()
    page.wait_for_function("sessions[4].position > .3")
    # An ordinary scroll transfers playback, then resumes at the previous position.
    page.locator("article").nth(5).evaluate("el => el.scrollIntoView()")
    page.wait_for_function("current === 5 && sessions[5].position > .1")
    saved = page.evaluate("sessions[4].position")
    assert page.locator('.play[aria-label="Pause"]').count() == 1
    page.wait_for_function("sessions[5].position > .45")
    assert page.evaluate("sessions[4].position") == saved
    watcher.evaluate("el => el.scrollIntoView()")
    page.wait_for_function("t => current === 4 && active().position > t", arg=saved)
    watcher.locator(".screen").click()
    assert page.evaluate("!playing")
    page.keyboard.press("ArrowRight")
    assert page.evaluate("active().position > 3")
    page.evaluate("active().seek(9.5)")
    assert watcher.locator(".excerpt[aria-current] .location").inner_text().startswith("examples/App/Shell.hs")
    page.locator("#tour").click()
    page.wait_for_function("following && current === 0 && playing")
    page.evaluate("active().seek(recordings[0].duration - .15)")
    page.wait_for_function("current === 1 && active().position > 0")
    page.locator("#tour").click()
    assert page.evaluate("!playing && !following")
    # Without Play all, finishing a clip leaves the reader's scroll position alone.
    page.locator("article").nth(1).locator(".play").click()
    page.evaluate("active().seek(recordings[1].duration - .1)")
    page.wait_for_function("!playing")
    assert page.evaluate("current === 1")


def check_player(browser, root):
    guide = json.loads(Path(__file__).with_name("guide.json").read_text())
    ctx = browser.new_context(viewport={"width": 1680, "height": 950}, reduced_motion="reduce", offline=True)
    errors = []
    ctx.on("request", lambda r: errors.append(r.url) if r.url.startswith("http") else None)
    page, image = ctx.new_page(), ctx.new_page()
    image.emulate_media(reduced_motion="no-preference")
    for tab in (page, image):
        tab.on("pageerror", lambda error: errors.append(str(error)))
    page.goto((root / "index.html").as_uri())
    notices = page.locator("#notices").evaluate("async a => (await fetch(a.href)).text()")
    for name in ("wai-app-static", "scotty"):
        assert Path(f"upstream/{name}.LICENSE").read_text() in notices
    clips = sorted(root.glob("[0-9][0-9]-*.cast"))
    assert page.locator("article").count() == page.locator("#jump option").count() == len(clips) == 11
    assert page.locator('.play[aria-label="Play"]').count() == 11
    assert page.evaluate("new Set([...document.querySelectorAll('[id]')].map(n=>n.id)).size === document.querySelectorAll('[id]').length")
    cues = sum(check_session(page, image, i, path, guide[path.stem]) for i, path in enumerate(clips))
    image.emulate_media(reduced_motion="reduce")
    assert image.locator(".still").first.is_visible()
    assert image.locator(".sample").evaluate_all("els => els.every(e => getComputedStyle(e).opacity === '1')")
    image.close()
    check_video(page, root)
    count = page.locator(".excerpt").count()
    assert page.locator('[id="05-directory-watcher"] .excerpt').count() >= 3
    assert page.locator('[id="11-signal-console"] .excerpt').count() >= 4
    check_layout(page, count)
    check_navigation(page, root)
    assert not errors, errors
    ctx.close()
    print(f"{len(clips)} offline sessions and SVGs, {cues} subtitles, {count} excerpts and source links, "
          "window sync, downloads, board alignment, responsive layout, scrolling and continuous playback OK")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--dir", type=Path, default=Path("demos/recordings"))
    args = cli.parse_args()
    with sync_playwright() as pw:
        browser = pw.chromium.launch(executable_path=shutil.which("chromium"), args=["--disable-dev-shm-usage"])
        check_player(browser, args.dir.resolve())
        browser.close()

#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Open the app's exercise page the way the app does and try everything on it (needs Playwright and Chrome).

The page gets motions.json and the settings before it runs, as ExerciseViewer.swift gives them (window.__MW_LIBRARY__,
window.__MW_CONFIG__), at the sizes the web view has on iPhones and iPads (portrait and landscape, light and dark,
three languages). It checks that every exercise draws, that the controls work (play, slow motion, the timeline,
the views, turning and zooming, the close-ups, the guides, the three tabs), that nothing is drawn while the page is
paused or still, that nothing is loaded from anywhere, and that the layout fits; and Follow Along's mode (the page
only the figure, played by the app's commands: select, play, pause, seek, rate, playback). Screenshots go to OUT.

This is Chrome, not Safari: it checks the page, not the iOS web view. On a Mac, the same page runs in the app on
the iOS Simulator (Checks/check-on-mac.sh builds it).

    python3 check_viewer.py OUT_DIR [--chrome /path/to/chrome]
"""
import argparse
import json
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[3]
LIB = ROOT / 'MoveWell/Features/Exercise/Library'
PAGE = (LIB / 'exercise-library.html').as_uri()
DATA = (LIB / 'motions.json').read_text(encoding='utf-8')
EXERCISES = json.loads(DATA)['exercises']

# The web view's size in the app (points): the screen less the status bar, the inline title, the tab bar and the
# bottom bar with "Done today"; on iPad in landscape, also less the list beside it.
DEVICES = {
    'iphone-se': dict(viewport={'width': 375, 'height': 500}, device_scale_factor=2),
    'iphone-15': dict(viewport={'width': 393, 'height': 614}, device_scale_factor=3),
    'iphone-15-pro-max': dict(viewport={'width': 430, 'height': 690}, device_scale_factor=3),
    'iphone-15-landscape': dict(viewport={'width': 734, 'height': 290}, device_scale_factor=3),
    'ipad-portrait': dict(viewport={'width': 820, 'height': 1000}, device_scale_factor=2),
    'ipad-landscape': dict(viewport={'width': 860, 'height': 640}, device_scale_factor=2),
    'ipad-pro-13-landscape': dict(viewport={'width': 1046, 'height': 860}, device_scale_factor=2),
}

COUNT_FRAMES = """
window.__frames = 0;
const _raf = window.requestAnimationFrame.bind(window);
window.requestAnimationFrame = cb => { window.__frames++; return _raf(cb); };
"""


def boot(ctx, config, library=True):
    page = ctx.new_page()
    errors, requests = [], []
    page.on('pageerror', lambda e: errors.append(str(e)))
    page.on('console', lambda m: m.type == 'error' and errors.append(m.text))
    page.on('request', lambda r: requests.append(r.url))
    if library:
        page.add_init_script('window.__MW_LIBRARY__ = ' + DATA + ';')
    if config is not None:
        page.add_init_script('window.__MW_CONFIG__ = ' + json.dumps(config) + ';')
    page.add_init_script(COUNT_FRAMES)
    page.goto(PAGE)
    page.wait_for_timeout(300)
    return page, errors, requests


def frames(page, ms=1000):
    page.evaluate('window.__frames = 0')
    page.wait_for_timeout(ms)
    return page.evaluate('window.__frames')


def canvas_varied(page):
    """The picture is not blank: the canvas has more than a few colours."""
    return page.evaluate("""() => { const c = document.getElementById('view'), x = document.createElement('canvas');
        x.width = 64; x.height = 64; const g = x.getContext('2d'); g.drawImage(c, 0, 0, 64, 64);
        const d = g.getImageData(0, 0, 64, 64).data, seen = new Set();
        for (let i = 0; i < d.length; i += 4) seen.add((d[i] >> 3) + ',' + (d[i+1] >> 3) + ',' + (d[i+2] >> 3));
        return seen.size; }""")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('out', type=Path)
    ap.add_argument('--chrome', default='/usr/bin/google-chrome')
    a = ap.parse_args()
    a.out.mkdir(parents=True, exist_ok=True)
    problems, notes = [], []

    def need(ok, what):
        if not ok:
            problems.append(what)

    with sync_playwright() as p:
        b = p.chromium.launch(executable_path=a.chrome, args=['--no-sandbox', '--enable-unsafe-swiftshader'])

        # 1. Every size, light and dark: it fits, it draws, it loads nothing.
        for name, dev in DEVICES.items():
            for theme in ('light', 'dark'):
                ctx = b.new_context(has_touch=True, is_mobile=True, **dev)
                cfg = {'exercise': 'deskbreak_chair_neck_turn', 'lang': 'zh' if theme == 'dark' else 'en', 'theme': theme, 'ts': 1}
                page, errors, requests = boot(ctx, cfg)
                page.wait_for_timeout(1200)
                lay = page.evaluate("""() => { const r = s => { const e = document.querySelector(s); if (!e || e.hidden || getComputedStyle(e).display === 'none') return null; const b = e.getBoundingClientRect(); return [b.left, b.top, b.right, b.bottom]; };
                    return { w: innerWidth, h: innerHeight, sw: document.documentElement.scrollWidth, sh: document.documentElement.scrollHeight,
                             stage: r('#stage'), panel: r('#panel-move'), tabs: r('.tabs'), controls: r('#teach-controls'), top: r('.top'), gallery: r('.db-gallery'), picker: r('#picker'),
                             bg: getComputedStyle(document.querySelector('.device')).backgroundColor, renderer: document.documentElement.dataset.renderer }; }""")
                tag = f'{name}/{theme}'
                need(not errors, f'{tag}: errors {errors}')
                need(all(u.startswith('file://') and u.endswith('exercise-library.html') for u in requests), f'{tag}: loaded {requests}')
                need(lay['sw'] <= lay['w'] + 1 and lay['sh'] <= lay['h'] + 1, f'{tag}: page larger than the web view {lay}')
                need(lay['top'] is None and lay['gallery'] is None and lay['picker'] is None, f'{tag}: the app shows the title and list, not the page')
                need(lay['tabs'] and lay['tabs'][3] <= lay['h'] + 1, f'{tag}: tabs cut off')
                need(lay['stage'] and lay['stage'][3] - lay['stage'][1] >= (180 if 'landscape' not in name or 'ipad' in name else 150), f'{tag}: figure too small {lay["stage"]}')
                need(lay['bg'] == ('rgb(22, 21, 19)' if theme == 'dark' else 'rgb(251, 248, 244)'), f'{tag}: background {lay["bg"]}')
                if lay['w'] >= 700:
                    need(lay['stage'][2] <= lay['panel'][0] + 1, f'{tag}: wide screens put the card beside the figure {lay}')
                need(canvas_varied(page) > 12, f'{tag}: blank picture')
                notes.append(f'{tag}: {lay["w"]}×{lay["h"]}, renderer {lay["renderer"]}, stage {round(lay["stage"][2]-lay["stage"][0])}×{round(lay["stage"][3]-lay["stage"][1])}')
                page.screenshot(path=str(a.out / f'{name}-{theme}.png'))
                ctx.close()

        # 2. Everything on one iPhone.
        ctx = b.new_context(has_touch=True, is_mobile=True, **DEVICES['iphone-15'])
        page, errors, requests = boot(ctx, {'exercise': EXERCISES[0]['id'], 'lang': 'en', 'theme': 'light', 'ts': 1})
        # every exercise draws, in every language
        for lang in ('en', 'zh', 'es'):
            page.evaluate(f"__mw.configure({{lang: '{lang}'}})")
            for i, e in enumerate(EXERCISES):
                page.evaluate(f"__mw.configure({{exercise: '{e['id']}'}})")
                page.wait_for_timeout(40)
                page.evaluate('__mw.draw()')
                got = page.evaluate("({ i: __mw.state.task, title: document.getElementById('moveTitle').textContent, tab: __mw.state.tab })")
                need(got['i'] == i and got['tab'] == 'move', f'{e["id"]}: not shown {got}')
                want = e['name'][lang]
                need(got['title'] == want, f'{e["id"]} {lang}: title {got["title"]!r} ≠ {want!r}')
                if lang == 'en':
                    need(canvas_varied(page) > 12, f'{e["id"]}: blank')
        need(not errors, f'exercises: errors {errors}')
        words = {}
        for lang in ('zh', 'en', 'es'):
            page.evaluate(f"__mw.configure({{lang: '{lang}'}})")
            words[lang] = page.evaluate("[...document.querySelectorAll('.tabs button')].map(b => b.textContent).join('|') + ' / ' + document.getElementById('play').textContent + ' / ' + document.getElementById('teach-auto').textContent")
        need(words['zh'].startswith('动作|摆放|要点'), f'zh words {words["zh"]}')
        need(words['es'].startswith('Movimiento|Preparación|Claves'), f'es words {words["es"]}')
        need(words['en'].startswith('Movement|Setup|Key points'), f'en words {words["en"]}')
        page.evaluate("__mw.configure({lang: 'en', exercise: 'deskbreak_chair_neck_turn'})")
        page.wait_for_timeout(1500)
        # close-ups: the neck by itself; whole body on request; back again
        st = lambda: page.evaluate('({dist: __mw.goal.dist, az: __mw.goal.az, playing: __mw.state.playing, t: __mw.state.t, slow: __mw.state.slow, tab: __mw.state.tab})')
        need(st()['dist'] < 1.5, f'neck close-up {st()}')
        need(page.evaluate("!document.getElementById('teach-metric').hidden && /From start/.test(document.getElementById('teach-metric').textContent)"), 'neck measurement shown')
        page.click('#teach-full')
        need(st()['dist'] > 3, f'full body {st()}')
        page.click('#teach-auto')
        need(st()['dist'] < 1.5, 'auto close-up again')
        page.evaluate("__mw.configure({exercise: 'deskbreak_shoulder_shrugs'})")
        page.wait_for_timeout(300)
        need(st()['dist'] < 1.6, f'shoulder close-up {st()}')
        page.evaluate('__mw.draw()')
        need(page.evaluate("/Shoulder height change/.test(document.getElementById('teach-metric').textContent)"), 'shoulder measurement')
        page.click('#teach-guides')
        page.evaluate('__mw.draw()')
        need(page.evaluate("document.getElementById('teach-metric').hidden"), 'guides off hides the measurement')
        page.click('#teach-guides')
        page.evaluate("__mw.configure({exercise: 'deskbreak_chair_twist'})")
        page.wait_for_timeout(300)
        need(st()['dist'] > 3, f'trunk exercises show the whole body {st()}')
        # playing draws; paused and still draws nothing; off screen draws nothing
        playing = frames(page)
        need(playing >= 10 and page.evaluate('__mw.isDrawing()'), f'playing: {playing} frames/s')
        t0 = st()['t']
        page.click('#play')
        need(st()['playing'] is False, 'pause')
        page.wait_for_timeout(1800)
        still = frames(page)
        need(still == 0 and not page.evaluate('__mw.isDrawing()'), f'paused and settled: {still} frames/s')
        page.click('#play')
        page.evaluate('__mw.setActive(false)')
        t1 = st()['t']
        hidden = frames(page)
        need(hidden == 0 and abs(st()['t'] - t1) < 1e-9, f'off screen: {hidden} frames/s, time moved {st()["t"] - t1}')
        page.evaluate('__mw.setActive(true)')
        page.wait_for_timeout(500)
        need(0 < st()['t'] - t1 < .8 or st()['t'] < t1, f'resumes without a jump {t1} → {st()["t"]}')
        # slow motion and the timeline
        page.click('#slow')
        need(st()['slow'] is True, 'slow')
        a0 = st()['t']; page.wait_for_timeout(1000); a1 = st()['t']
        dur = next(e['duration_s'] for e in EXERCISES if e['id'] == 'deskbreak_chair_twist')
        step = (a1 - a0) % dur
        need(.2 < step < .5, f'slow motion advances about 0.35 s a second: {step}')
        page.click('#slow')
        page.evaluate("const s = document.getElementById('teach-scrub'); s.value = '500'; s.dispatchEvent(new Event('input', {bubbles: true}))")
        need(abs(st()['t'] - dur / 2) < 1e-6 and st()['playing'] is False, f'timeline {st()}')
        # views, turning, zooming
        page.click('#views [data-view=side]')
        need(abs(st()['az'] - 1.5707963) < 1e-3, f'side view {st()}')
        box = page.locator('#view').bounding_box()
        az0 = page.evaluate('__mw.cam.az')
        cx, cy = box['x'] + box['width'] / 2, box['y'] + box['height'] / 2
        page.mouse.move(cx, cy); page.mouse.down(); page.mouse.move(cx + 80, cy, steps=6); page.mouse.up()
        need(abs(page.evaluate('__mw.cam.az') - az0) > .3, 'dragging turns the figure')
        d0 = page.evaluate('__mw.goal.dist')
        page.mouse.wheel(0, -300)
        page.wait_for_timeout(100)
        need(page.evaluate('__mw.goal.dist') < d0, 'zoom in')
        # the three tabs
        page.click('.tabs [data-tab=setup]')
        setup = page.evaluate("({ need: document.getElementById('need').textContent, gate: document.querySelectorAll('#gate li').length, phone: getComputedStyle(document.getElementById('phoneBtn')).display, title: document.querySelector('#panel-setup h2').textContent })")
        need('chair' in setup['need'] and setup['gate'] == 3 and setup['phone'] == 'none' and setup['title'] == 'Setup and safety', f'setup {setup}')
        page.evaluate("__mw.configure({exercise: 'deskbreak_y_raise'})")
        need(st()['tab'] == 'move', 'a new exercise opens on Movement')
        page.click('.tabs [data-tab=setup]')
        need('sturdy' in page.evaluate("document.getElementById('need').textContent"), 'standing: something sturdy within reach')
        page.click('.tabs [data-tab=points]')
        pts = page.evaluate("({ safe: document.getElementById('safe').textContent, src: document.getElementById('src').textContent })")
        need('chest pain' in pts['safe'] and 'Desk Break (MIT licence)' in pts['src'], f'key points {pts}')
        page.click('.tabs [data-tab=move]')
        # text size and Low Power Mode
        page.evaluate("__mw.configure({ts: 1.5})")
        fs = page.evaluate("getComputedStyle(document.getElementById('moveShows')).fontSize")
        need(fs == '21px', f'text size 1.5 → {fs}')
        page.evaluate("__mw.configure({ts: 1, lowPower: true})")
        page.wait_for_timeout(100)
        dpr = page.evaluate("document.getElementById('view').width / document.getElementById('view').clientWidth")
        need(abs(dpr - 1.5) < .02, f'Low Power Mode draws at 1.5×: {dpr}')
        page.evaluate("__mw.configure({lowPower: false})")
        page.wait_for_timeout(100)
        need(abs(page.evaluate("document.getElementById('view').width / document.getElementById('view').clientWidth") - 2) < .02, 'back to 2×')
        # speed of one picture (desktop Chrome, only a rough guide for the phone)
        ms = page.evaluate("() => { const t = performance.now(); for (let i = 0; i < 30; i++) __mw.draw(); return (performance.now() - t) / 30; }")
        notes.append(f'one picture: {ms:.1f} ms in desktop Chrome ({page.evaluate("document.documentElement.dataset.renderer")})')
        need(not errors, f'controls: errors {errors}')
        need(all(u.startswith('file://') and u.endswith('exercise-library.html') for u in requests), f'loaded {requests}')
        ctx.close()

        # 5. Follow Along: the figure alone, played only by the app's commands, on the app's clock.
        for name, theme in (('iphone-15', 'light'), ('ipad-landscape', 'dark'), ('iphone-15-landscape', 'light')):
            ctx = b.new_context(has_touch=True, is_mobile=True, **DEVICES[name])
            page, errors, requests = boot(ctx, {'exercise': 'deskbreak_chair_neck_turn', 'lang': 'es', 'theme': theme, 'ts': 1, 'mode': 'follow'})
            page.wait_for_timeout(900)
            tag = f'follow {name}/{theme}'
            lay = page.evaluate("""() => { const shown = s => [...document.querySelectorAll(s)].some(e => e.offsetParent !== null);
                const r = document.getElementById('stage').getBoundingClientRect();
                return { follow: document.documentElement.classList.contains('follow'), w: innerWidth, h: innerHeight, stage: [r.width, r.height],
                         panel: shown('.panel'), tabs: shown('.tabs'), controls: shown('#teach-controls'), chips: shown('.chips'), hint: shown('.hint'),
                         playing: __mw.state.playing, metric: !document.getElementById('teach-metric').hidden }; }""")
            need(lay['follow'] and not (lay['panel'] or lay['tabs'] or lay['controls'] or lay['chips'] or lay['hint']), f'{tag}: only the figure {lay}')
            need(abs(lay['stage'][0] - lay['w']) < 1 and abs(lay['stage'][1] - lay['h']) < 1, f'{tag}: the figure fills the space {lay}')
            need(lay['playing'] is False, f'{tag}: still until the app says play')
            need(lay['metric'], f'{tag}: the teaching guides and measurement stay')
            need(canvas_varied(page) > 12, f'{tag}: blank')
            page.wait_for_timeout(1500)
            need(frames(page) == 0, f'{tag}: still and settled draws nothing')
            page.screenshot(path=str(a.out / f'follow-{name}-{theme}.png'))
            need(not errors and all(u.startswith('file://') and u.endswith('exercise-library.html') for u in requests), f'{tag}: {errors} {requests}')
            ctx.close()
        ctx = b.new_context(has_touch=True, is_mobile=True, **DEVICES['iphone-15'])
        page, errors, requests = boot(ctx, {'exercise': 'deskbreak_chair_neck_turn', 'lang': 'en', 'theme': 'light', 'ts': 1, 'mode': 'follow'})
        fs = lambda: page.evaluate('__mw.position()')
        dur = next(e['duration_s'] for e in EXERCISES if e['id'] == 'deskbreak_chair_shoulder_rolls')
        ok = page.evaluate("__mw.playback({exercise: 'deskbreak_chair_shoulder_rolls', t: 1, rate: 0.7, playing: true})")
        p0 = fs()
        need(ok and p0['exercise'] == 'deskbreak_chair_shoulder_rolls' and abs(p0['t'] - 1) < 1e-9 and p0['rate'] == 0.7 and p0['playing'] and p0['mode'] == 'follow',
             f'playback: exercise, place, rate, playing {p0}')
        page.wait_for_timeout(1000)
        adv = (fs()['t'] - 1) % dur
        need(.5 < adv < .85, f'plays at 0.7 on its own clock: {adv:.2f} s in 1 s')
        need(frames(page, 500) >= 5, 'playing draws')
        page.evaluate('__mw.pause()')
        t1 = fs()['t']
        page.wait_for_timeout(1500)
        need(not fs()['playing'] and abs(fs()['t'] - t1) < 1e-9 and frames(page) == 0, f'pause: still, nothing drawn {fs()}')
        page.evaluate(f'__mw.seek({dur})')
        need(fs()['t'] == 0, 'the end of a demonstration is the start of the next')
        page.evaluate('__mw.seek(-3)'); need(fs()['t'] == 0, 'no negative time')
        page.evaluate(f'__mw.seek({dur / 2})'); need(abs(fs()['t'] - dur / 2) < 1e-9, 'seek')
        page.evaluate("__mw.setRate('fast')"); need(fs()['rate'] == 1, 'a bad rate is 1')
        page.evaluate('__mw.setRate(9)'); need(fs()['rate'] == 2, 'rate at most 2')
        need(page.evaluate("__mw.select('no-such-exercise')") is False and fs()['exercise'] == 'deskbreak_chair_shoulder_rolls', 'an unknown exercise changes nothing')
        need(page.evaluate("__mw.playback({exercise: 'no-such-exercise', playing: true})") is False and not fs()['playing'], 'nor plays')
        page.evaluate("__mw.configure({tab: 'setup'})")
        need(page.evaluate('__mw.state.tab') == 'move', 'Follow Along stays on the figure')
        page.evaluate("__mw.configure({exercise: 'deskbreak_chin_tuck'})")
        need(fs()['exercise'] == 'deskbreak_chin_tuck' and fs()['t'] == 0 and not fs()['playing'], f'configure selects, at the start, still {fs()}')
        # back to explore: the page's own controls, playing by itself, at its own speed
        page.evaluate("__mw.setRate(.7); __mw.configure({mode: 'explore'})")
        ex = page.evaluate("({ follow: document.documentElement.classList.contains('follow'), panel: document.getElementById('panel-move').offsetParent !== null, playing: __mw.state.playing, rate: __mw.state.rate })")
        need(ex == {'follow': False, 'panel': True, 'playing': True, 'rate': 1}, f'explore again {ex}')
        need(not errors and all(u.startswith('file://') and u.endswith('exercise-library.html') for u in requests), f'follow commands: {errors} {requests}')
        ctx.close()
        # Reduce Motion: explore starts still; Follow Along plays when the person pressed Start.
        ctx = b.new_context(reduced_motion='reduce', **DEVICES['iphone-15'])
        page, errors, _ = boot(ctx, {'exercise': 'deskbreak_chair_neck_turn', 'lang': 'en', 'theme': 'light', 'ts': 1})
        need(page.evaluate('__mw.state.playing') is False, 'Reduce Motion: explore starts still')
        page.evaluate("__mw.configure({mode: 'follow'}); __mw.playback({exercise: 'deskbreak_chair_twist', t: 0, rate: 1, playing: true})")
        page.wait_for_timeout(600)
        need(page.evaluate('__mw.state.playing') and page.evaluate('__mw.state.t') > .3, 'Reduce Motion: Follow Along plays on Start')
        cam = page.evaluate('[__mw.cam.dist, __mw.goal.dist]')
        need(abs(cam[0] - cam[1]) < 1e-6, f'Reduce Motion: the camera jumps to the new exercise, no glide {cam}')
        need(not errors, f'reduce motion: {errors}')
        ctx.close()

        # The app's readiness check (ExerciseViewer, UX roadmap 2.5): after the next drawn frame, the page says which
        # exercise it drew, with the app's request number; nothing while it is inactive; nothing loaded for it.
        ctx = b.new_context(**DEVICES['iphone-15'])
        page, errors, requests = boot(ctx, {'exercise': 'deskbreak_chair_neck_turn', 'lang': 'en', 'theme': 'light', 'ts': 1, 'mode': 'follow'})
        page.evaluate("window.__acks = []; window.webkit = { messageHandlers: { mwReady: { postMessage: m => window.__acks.push(m) } } }")
        page.evaluate("__mw.playback({exercise: 'deskbreak_chair_twist', t: 0, rate: 1, playing: false}); __mw.ack(7)")
        page.wait_for_timeout(300)
        acks = page.evaluate('window.__acks')
        need(acks == [{'gen': 7, 'exercise': 'deskbreak_chair_twist'}], f'ready: one answer, for the exercise asked for {acks}')
        page.evaluate("window.__acks = []; __mw.setActive(false); __mw.playback({exercise: 'deskbreak_chair_shoulder_rolls', t: 0}); __mw.ack(8)")
        page.wait_for_timeout(300)
        need(page.evaluate('window.__acks') == [], 'ready: no answer while the page draws nothing (off screen)')
        page.evaluate('__mw.setActive(true)')
        page.wait_for_timeout(300)
        acks = page.evaluate('window.__acks')
        need(acks == [{'gen': 8, 'exercise': 'deskbreak_chair_shoulder_rolls'}], f'ready: answered once on screen again {acks}')
        page.evaluate("window.__acks = []; __mw.ack(9); __mw.ack(10)")
        page.wait_for_timeout(300)
        acks = page.evaluate('window.__acks')
        need(acks == [{'gen': 10, 'exercise': 'deskbreak_chair_shoulder_rolls'}], f'ready: only the latest request is answered {acks}')
        page.evaluate("delete window.webkit; __mw.ack(11)")
        page.wait_for_timeout(200)
        need(not errors and all(u.startswith('file://') and u.endswith('exercise-library.html') for u in requests), f'ready: {errors} {requests}')
        ctx.close()

        # Moved between screens (the TV and the phone): the canvas keeps its box's shape even when the size change is
        # missed — the app's relayout and every drawn frame measure again; nothing is stretched.
        ctx = b.new_context(**DEVICES['iphone-15'])
        page, errors, _ = boot(ctx, {'exercise': 'deskbreak_chair_neck_turn', 'lang': 'en', 'theme': 'dark', 'ts': 1, 'mode': 'follow'})
        page.wait_for_timeout(300)
        shape = "(() => { const v = document.getElementById('view'), r = v.getBoundingClientRect(); return [v.width / v.height, r.width / r.height]; })()"
        page.evaluate("(() => { const v = document.getElementById('view'); v.width = 1920; v.height = 1080; })()")   # left at the TV's shape
        page.evaluate('__mw.relayout()')
        page.wait_for_timeout(300)
        buf, box = page.evaluate(shape)
        need(abs(buf - box) < 0.02, f'relayout: the canvas has its box\'s shape again ({buf:.3f} vs {box:.3f})')
        page.evaluate("(() => { const v = document.getElementById('view'); v.width = 1920; v.height = 1080; })()")
        page.evaluate("__mw.playback({exercise: 'deskbreak_chair_twist', t: 0, rate: 1, playing: false})")
        page.wait_for_timeout(300)
        buf, box = page.evaluate(shape)
        need(abs(buf - box) < 0.02, f'next drawn frame: no stretched figure without the observer ({buf:.3f} vs {box:.3f})')
        page.set_viewport_size({'width': 1280, 'height': 720})
        page.wait_for_timeout(300)
        page.set_viewport_size({'width': 393, 'height': 614})
        page.wait_for_timeout(300)
        buf, box = page.evaluate(shape)
        need(abs(buf - box) < 0.02 and not errors, f'TV size and back: {buf:.3f} vs {box:.3f} {errors}')
        page.screenshot(path=str(a.out / 'after-tv.png'))
        ctx.close()

        # 3. Without the data: a message, not a broken page.
        ctx = b.new_context(**DEVICES['iphone-15'])
        page, errors, _ = boot(ctx, {'lang': 'en'}, library=False)
        need(page.evaluate('document.body.textContent.trim()') == 'No exercise data.' and len(errors) == 1, f'no data: {errors}')
        ctx.close()

        # 4. On its own (the browser preview): the picker, the search and the filter.
        ctx = b.new_context(**DEVICES['ipad-portrait'])
        page, errors, _ = boot(ctx, None)
        page.evaluate("(() => { const s = document.getElementById('db-filter'); s.value = 'seated'; s.dispatchEvent(new Event('change')); })()")
        seated = page.evaluate("document.querySelectorAll('#picker button').length")
        need(seated == sum(e['mode'] == 'seated' for e in EXERCISES), f'filter seated: {seated}')
        page.fill('#db-search', 'neck')
        found = page.evaluate("document.querySelectorAll('#picker button').length")
        need(found == sum(e['mode'] == 'seated' and 'neck' in (e['id'] + e['name']['en']).lower() for e in EXERCISES), f'search: {found}')
        need(not errors, f'standalone errors {errors}')
        page.screenshot(path=str(a.out / 'standalone.png'))
        ctx.close()
        b.close()

    for n in notes:
        print('  ', n)
    for pr in problems:
        print('PROBLEM:', pr)
    print('FAIL' if problems else f'PASS: {len(EXERCISES)} exercises × 3 languages, {len(DEVICES)} sizes × light/dark, controls, close-ups, guides, pausing, no loads; Follow Along mode and commands, the readiness answer, the canvas’s shape after a move between screens, Reduce Motion.')
    return 1 if problems else 0


if __name__ == '__main__':
    raise SystemExit(main())

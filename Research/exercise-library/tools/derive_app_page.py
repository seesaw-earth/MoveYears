#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Turn the OpenMotionLibrary v0.5 viewer (index.html) into MoveWell's exercise page.

Usage: python3 -I make_exercise_page.py <v05 index.html> <out exercise-library.html>

What changes (the renderer itself, its figure, depth buffer, close-ups and guides are kept as they are):
- the embedded motion data is removed: the app injects motions.json (window.__MW_LIBRARY__) before the page runs;
- the app's settings come in as window.__MW_CONFIG__ (exercise, tab, lang, theme, ts, lowPower) and later through
  __mw.configure(); __mw.setActive(false) stops all drawing while the page is not on screen;
- drawing stops by itself when nothing moves (paused, camera settled, no finger on the figure);
- text follows the app's text size (--ts); embedded, the page fills the screen (two columns when wide);
- Spanish words beside Chinese and English; no phone in the scene (nothing is filmed here);
- a Content-Security-Policy that allows no loads at all.
"""
import re
import sys
from pathlib import Path

src, out = Path(sys.argv[1]), Path(sys.argv[2])
h = src.read_text(encoding='utf-8')


def once(text, a, b):
    n = text.count(a)
    if n != 1:
        raise SystemExit(f'expected one match, got {n}: {a[:90]!r}')
    return text.replace(a, b, 1)


# ---------------------------------------------------------------- head
h = once(h, '<!-- MoveWell — Copyright (C) 2026 Ziqing Shi. SPDX-License-Identifier: AGPL-3.0-only -->\n',
         '<!-- MoveWell — Copyright (C) 2026 Ziqing Shi. SPDX-License-Identifier: AGPL-3.0-only\n'
         '     The exercise library viewer, from OpenMotionLibrary v0.5 (MoveYears). In MoveWell it is shown by\n'
         '     Features/Exercise/ExerciseViewer.swift, which injects the motion data (Library/motions.json, the only copy)\n'
         '     as window.__MW_LIBRARY__ and the settings as window.__MW_CONFIG__ before this page runs. To open it in a\n'
         '     browser, build a preview with Research/exercise-library/tools/build_preview.py.\n'
         '     The movements are procedural teaching prototypes: not clinically or biomechanically validated, and\n'
         '     not a prescription. -->\n')
h = once(h, '<meta charset="utf-8">\n',
         '<meta charset="utf-8">\n'
         '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; script-src \'unsafe-inline\'; style-src \'unsafe-inline\'; img-src data:">\n')
h = once(h, '<title>MoveYears · Exercise Library Prototype</title>', '<title>MoveYears · Exercise library</title>')

# ---------------------------------------------------------------- styles
style_start = h.index('<style>')
style_end = h.index('</style>')
css = h[style_start:style_end]
# Text follows the app's text size; text drawn over the figure grows less, so the figure keeps its room.
css = re.sub(r'font-size:\s*([\d.]+)px', r'font-size: calc(\1px * var(--ts))', css)
css = re.sub(r'font:\s*(\d{3})\s+([\d.]+)px/', r'font: \1 calc(\2px * var(--ts))/', css)
css = once(css, 'font: 15px/1.5 var(--sans);', 'font: calc(15px * var(--ts))/1.5 var(--sans);')
for sel in ('.chip {', '.chip.note {', '.cue {', '.frame-check span {', '.hint {', '.tabs button {'):
    i = css.index(sel)
    j = css.index('}', i)
    css = css[:i] + css[i:j].replace('var(--ts)', 'var(--tsc)') + css[j:]
css = once(css, 'pointer-events:none;font-size: calc(12px * var(--ts));', 'pointer-events:none;font-size: calc(12px * var(--tsc));')
css = once(css, '    color-scheme: light dark;\n',
           '    color-scheme: light dark;\n'
           '    --ts: 1; --tsc: min(var(--ts), 1.25);\n'
           '    --guide-l: #126C78; --guide-r: #B96928; --guide-n: #806F60;\n')
dark = '--frame: #0D0C0B; --shadow: rgba(0, 0, 0, .45);\n'
assert css.count(dark) == 2, css.count(dark)
css = css.replace(dark, '--frame: #0D0C0B; --shadow: rgba(0, 0, 0, .45);\n'
                        '      --guide-l: #6FBBC6; --guide-r: #E39A5B; --guide-n: #B2A393;\n')
css += '''
  /* In the app: the page fills the screen; the app shows the title, the list and the search. Wide screens (iPad,
     iPhone on its side) put the figure on the left and the card on the right. Controls are at least 44 points. */
  .embed body { background: var(--paper); }
  .embed .device { width: 100vw; height: 100vh; height: 100dvh; border: 0; border-radius: 0; box-shadow: none; }
  .embed .top, .embed .db-gallery, .embed .picker { display: none; }
  .embed .btn, .embed .teach-controls button { min-height: 44px; }
  .embed .seg button { min-height: 40px; }
  .embed .teach-controls { padding: 8px 14px; gap: 6px; }
  .embed #teach-scrub { height: 36px; }
  .embed ol.steps li { min-height: 44px; }
  /* the app's title bar already names the exercise; on phones the figure needs the room more than the one-line
     description (the "not clinically validated" tag stays) */
  .embed #moveTitle { display: none; }
  .embed #moveTags { margin-top: 0; }
  @media (max-width: 699px), (max-height: 500px) { .embed #moveShows { display: none; } }
  @media (min-width: 700px) {
    .embed .device { display: grid; grid-template-columns: minmax(0, 1fr) clamp(300px, 38%, 460px); grid-template-rows: auto minmax(0, 1fr) auto; }
    .embed .stage { grid-column: 1; grid-row: 1 / 4; min-height: 0; }
    .embed .teach-controls { grid-column: 2; grid-row: 1; padding: 14px 18px 4px; }
    .embed .panel { grid-column: 2; grid-row: 2; max-height: none; padding: 14px 22px; }
    .embed .tabs { grid-column: 2; grid-row: 3; }
    .embed .teach-controls, .embed .panel, .embed .tabs { border-left: 1px solid var(--line); }
  }
'''
h = h[:style_start] + css + h[style_end:]

# ---------------------------------------------------------------- body
h = once(h, '      <button type="button" data-lang="en">EN</button>\n',
         '      <button type="button" data-lang="en">EN</button>\n      <button type="button" data-lang="es">ES</button>\n')
# Nothing is filmed in the exercise library: no phone, no "what the phone sees".
h = once(h, '<button class="btn primary wide" type="button" id="phoneBtn" aria-pressed="false"></button>',
         '<button class="btn primary wide" type="button" id="phoneBtn" aria-pressed="false" hidden></button>')
h = once(h, '<h3 data-i18n="h_phone"></h3>', '<h3 data-i18n="h_phone" hidden></h3>')
h = once(h, '<p id="phoneText" style="margin-bottom:4px"></p>', '<p id="phoneText" style="margin-bottom:4px" hidden></p>')
h = once(h, '<div id="phoneTags"></div>', '<div id="phoneTags" hidden></div>')

# ---------------------------------------------------------------- script: settings
h = once(h, "const $$ = (s, r = document) => [...r.querySelectorAll(s)];\n",
         """const $$ = (s, r = document) => [...r.querySelectorAll(s)];

/* ============================================================ the app */
// In MoveWell this page is shown by Features/Exercise/ExerciseViewer.swift, which sets, before the page runs,
// window.__MW_LIBRARY__ (Library/motions.json) and window.__MW_CONFIG__: { exercise: an id from motions.json,
// tab: move | setup | points, lang: zh | en | es, theme: light | dark, ts: text scale, lowPower: true | false }.
// The same settings can go in the address of a preview: exercise-library-preview.html?embed=1&lang=es&exercise=…
const CFG = Object.assign(Object.fromEntries(new URLSearchParams(location.search)), window.__MW_CONFIG__ || {});
const EMBED = !!window.__MW_CONFIG__ || CFG.embed === '1';
if (EMBED) {
  document.documentElement.classList.add('embed');
  // the page fills the app's screen; pinching zooms the figure, not the page
  document.querySelector('meta[name=viewport]').setAttribute('content', 'width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no');
}
const LANGS = ['zh', 'en', 'es'];
""")

# ---------------------------------------------------------------- words
h = once(h, "    setup_title: '东西怎么摆，手机放哪', phone_on:", "    setup_title: '准备与安全', phone_on:")
h = once(h, "h_helper: '帮手', h_gate: '先确认：有一条不符合，今天就不做这项',",
         "h_helper: '需要帮助时', h_gate: '先确认：有一条不符合，今天就不做这个动作',")
h = once(h, "h_counts: '怎样才算', h_bad: '常见错误'", "h_counts: '请注意', h_bad: '常见错误'")
h = once(h, "    sub: '健身动作库 · 原型', hint: '拖动可以绕着看，双指或滚轮缩放',",
         "    sub: '健身动作库 · 原型', hint: '拖动可以绕着看，双指或滚轮缩放', hint_touch: '拖动可以绕着看，双指缩放',")
h = once(h, "    sub: 'Exercise library · prototype', hint: 'Drag to look around; pinch or scroll to zoom',",
         "    sub: 'Exercise library · prototype', hint: 'Drag to look around; pinch or scroll to zoom', hint_touch: 'Drag to look around; pinch to zoom',")
h = once(h, "    setup_title: 'What goes where, and the phone', phone_on:", "    setup_title: 'Setup and safety', phone_on:")
h = once(h, "h_helper: 'The helper', h_gate: 'First check: if any of these isn’t true, skip this test today',",
         "h_helper: 'If you need help', h_gate: 'First check: if any of these isn’t true, skip this exercise today',")
h = once(h, "h_counts: 'What counts', h_bad: 'Common mistakes'", "h_counts: 'Please note', h_bad: 'Common mistakes'")
h = once(h, """    src: 'Based on: {s}',
  },
};
""", """    src: 'Based on: {s}',
  },
  es: {
    sub: 'Biblioteca de ejercicios · prototipo', hint: 'Arrastre para mirar alrededor; pellizque o use la rueda para acercar', hint_touch: 'Arrastre para mirar alrededor; pellizque para acercar',
    tab_move: 'Movimiento', tab_setup: 'Preparación', tab_points: 'Claves',
    play: 'Reproducir', pause: 'Pausa', slow: 'Cámara lenta', v_front: 'Frente', v_side: 'Lado', v_above: 'Arriba',
    setup_title: 'Preparación y seguridad', phone_on: 'Volver a la sala', phone_off: 'Ver lo que ve el teléfono',
    h_need: 'Necesita', h_phone: 'El teléfono', h_helper: 'Si necesita ayuda', h_gate: 'Antes, compruebe: si algo de esto no se cumple, hoy no haga este ejercicio',
    points_title: 'Cómo hacerlo bien', k_bad: 'Error frecuente', k_ok: 'Correcto', m_overlay: 'Superpuesto', m_side: 'Lado a lado', h_counts: 'Tenga en cuenta', h_bad: 'Errores frecuentes', h_safe: 'Seguridad',
    portrait: 'Vertical', landscape: 'Horizontal', height: 'a unos {h} del suelo', dist: 'a {d}',
    timer: '⏱ {s} s', count: 'Repetición {n}', done: '{n} hechas', left: 'Quedan {s} s', go: '¡Ya!', stop: '¡Pare!',
    fast: 'Acelerado para la demostración', short: 'Demostración: {real} acortados a {demo} s',
    frame_ok: '✓ Todo el cuerpo se ve durante toda la prueba', frame_bad: 'A veces fuera de la imagen: {parts}', frame_scene_ok: '✓ También a la vista: {what}', frame_scene_bad: 'No se ve todo: {what}',
    part_head: 'la cabeza', part_feet: 'los pies', part_hands: 'las manos', sep: ', ',
    view_label: 'Demostración animada: {name}. Arrastre o use las flechas para girar.', new: 'nuevo',
    src: 'Fuente: {s}',
  },
};
""")
h = once(h, "let lang = (navigator.language || '').toLowerCase().startsWith('zh') ? 'zh' : 'en';\n",
         "const sysLang = (navigator.language || '').toLowerCase();\n"
         "let lang = LANGS.includes(CFG.lang) ? CFG.lang : sysLang.startsWith('zh') ? 'zh' : sysLang.startsWith('es') ? 'es' : 'en';\n")
h = once(h, "let s = UI[lang][k] ?? k;", "let s = UI[lang][k] ?? UI.en[k] ?? k;")
h = once(h, "const L = o => (o && typeof o === 'object' && !Array.isArray(o) && ('zh' in o)) ? o[lang] : o;\n",
         "/** A text in the page's language; English when a text has no Spanish yet. */\n"
         "const L = o => (o && typeof o === 'object' && !Array.isArray(o) && ('zh' in o || 'en' in o)) ? (o[lang] ?? o.en ?? o.zh) : o;\n"
         "/** Words in the code itself: Chinese, English, Spanish. */\n"
         "const tx = (zh, en, es) => lang === 'zh' ? zh : lang === 'es' ? (es ?? en) : en;\n")

# ---------------------------------------------------------------- the library: data comes from the app
h = once(h, "const T2 = (zh, en) => ({ zh, en });", "const T2 = (zh, en, es) => ({ zh, en, es: es ?? en });")
h = once(h, "  T2('今天没有胸痛、头晕、气短，也没有让人走不了、站不了的疼痛', 'No chest pain, dizziness or breathlessness today, and no pain that stops walking or standing'),",
         "  T2('今天没有胸痛、头晕、气短，也没有让人走不了、站不了的疼痛', 'No chest pain, dizziness or breathlessness today, and no pain that stops walking or standing', 'Hoy sin dolor en el pecho, mareo ni falta de aire, y sin dolor que impida caminar o estar de pie'),")
h = once(h, "  T2('过去 2 周没有摔倒或受伤；过去 3 个月腿、髋、背没做过手术', 'No fall or injury in the past 2 weeks; no leg, hip or back surgery in the past 3 months'),",
         "  T2('过去 2 周没有摔倒或受伤；过去 3 个月腿、髋、背没做过手术', 'No fall or injury in the past 2 weeks; no leg, hip or back surgery in the past 3 months', 'Sin caídas ni lesiones en las últimas 2 semanas; sin cirugía de piernas, caderas o espalda en los últimos 3 meses'),")
h = once(h, "  T2('不用别人扶，自己能从椅子上站起来', 'Can get up from a chair without someone’s help'),",
         "  T2('不用别人扶，自己能从椅子上站起来', 'Can get up from a chair without someone’s help', 'Puede levantarse de una silla sin ayuda de otra persona'),")
data_line = re.search(r'^const EXERCISE_LIBRARY = \{.*\};?$', h, flags=re.M)
assert data_line, 'no embedded library'
h = h[:data_line.start()] + (
    "// The motion data is not in this page. The app injects Library/motions.json, the one editable copy, as\n"
    "// window.__MW_LIBRARY__ before the page runs (a browser preview gets it from build_preview.py).\n"
    "const EXERCISE_LIBRARY = (window.__MW_LIBRARY__ && Array.isArray(window.__MW_LIBRARY__.exercises)) ? window.__MW_LIBRARY__ : { exercises: [] };\n"
    "const CATEGORY = { neck: T2('颈部', 'Neck', 'Cuello'), 'upper-body': T2('上肢', 'Upper body', 'Tren superior'), trunk: T2('躯干', 'Trunk', 'Tronco') };\n"
    "const MODE = { seated: T2('坐着', 'Seated', 'En silla'), standing: T2('站着', 'Standing', 'De pie') };"
) + h[data_line.end():]
h = once(h, "const need=chair?T2('稳固无轮椅子，靠墙摆放。','A stable, non-wheeled chair, secured against a wall.'):T2('仅供动作审核。','For motion review only.');",
         "const need=chair?T2('稳固无轮椅子，靠墙摆放。','A stable, non-wheeled chair, secured against a wall.','Una silla firme, sin ruedas, apoyada contra la pared.')"
         ":T2('站在稳固的东西旁边，需要时可以扶，比如台面或稳固的椅背。','Stand next to something sturdy you can hold if needed, like a counter or the back of a solid chair.','Póngase junto a algo firme a lo que pueda agarrarse si lo necesita, como una encimera o el respaldo de una silla firme.');")
h = once(h, "tags:[T2('动作原型 · 未临床验证','Motion prototype · not clinically validated'),T2(e.category,e.category)],",
         "tags:[T2('动作原型 · 未临床验证','Motion prototype · not clinically validated','Prototipo de movimiento · sin validación clínica'),CATEGORY[e.category]||T2(e.category,e.category),MODE[e.mode]||T2(e.mode,e.mode)],")
h = once(h, "h:T2('约 1.1 米高','about 1.1 m high'),d:T2('斜前方约 3 米','about 3 m diagonally in front')}",
         "h:T2('约 1.1 米高','about 1.1 m high','a unos 1,1 m de altura'),d:T2('斜前方约 3 米','about 3 m diagonally in front','a unos 3 m, en diagonal por delante')}")
h = once(h, "steps:[{t:0,s:T2('准备：稳住身体。','Prepare: establish a stable position.')},",
         "steps:[{t:0,s:T2('准备：稳住身体。','Prepare: establish a stable position.','Prepárese: adopte una posición estable.')},")
h = once(h, "s:T2('缓慢回到起始姿势；若为交替动作，再换另一侧。','Return slowly to the start; switch sides for alternating movements.')}]",
         "s:T2('缓慢回到起始姿势；若为交替动作，再换另一侧。','Return slowly to the start; switch sides for alternating movements.','Vuelva despacio a la posición inicial; en los movimientos alternos, cambie de lado.')}]")
h = once(h, "chip:tt=>(lang==='zh'?'示范 · ':'Demo · ')+num(tt,1)+' s'",
         "chip:tt=>tx('示范 · ','Demo · ','Demostración · ')+num(tt,1)+' s'")
h = once(h, "helperText:T2('需要协助或有跌倒风险者，应由专业人员评估及指导。','People needing assistance or at risk of falls should seek professional assessment and guidance.'),",
         "helperText:T2('需要协助或有跌倒风险者，应由专业人员评估及指导。','People needing assistance or at risk of falls should seek professional assessment and guidance.','Si necesita ayuda o tiene riesgo de caídas, pida antes una valoración y orientación a un profesional.'),")
h = once(h, "T2('这里显示动作示范，不是训练处方或自动评分。','This is an illustration, not a workout prescription or automated score.')",
         "T2('这里显示动作示范，不是训练处方或自动评分。','This is an illustration, not a workout prescription or automated score.','Es una ilustración, no una pauta de ejercicio ni una puntuación automática.')")
h = once(h, "bads:[T2('动作过快，或勉强进入不舒适的范围。','Moving too quickly or forcing an uncomfortable range.')]",
         "bads:[T2('动作过快，或勉强进入不舒适的范围。','Moving too quickly or forcing an uncomfortable range.','Moverse demasiado rápido o forzar un rango incómodo.')]")
h = once(h, "safe:[T2('胸痛、头晕、异常气短或新发疼痛时停止。','Stop for chest pain, dizziness, unusual breathlessness or new pain.'),T2('动作及适用人群需要专业复核。','Movement and suitability require professional review.')],src:'Adapted from Desk Break (MIT) / clinical review pending'});",
         "safe:[T2('胸痛、头晕、异常气短或新发疼痛时停止。','Stop for chest pain, dizziness, unusual breathlessness or new pain.','Pare si nota dolor en el pecho, mareo, falta de aire inusual o un dolor nuevo.'),"
         "T2('动作及适用人群需要专业复核。','Movement and suitability require professional review.','El movimiento y su idoneidad requieren revisión profesional.')],"
         "src:T2('改编自 Desk Break（MIT 许可）· 尚待临床审核','Adapted from Desk Break (MIT licence) · clinical review pending','Adaptado de Desk Break (licencia MIT) · pendiente de revisión clínica')});")
h = once(h, "$('#src').textContent = t('src', { s: tk.src });", "$('#src').textContent = t('src', { s: L(tk.src) });")

# ---------------------------------------------------------------- words in the code
h = once(h, "text: (lang === 'zh' ? '手机 · ' : 'Phone · ') + t(ph.land ? 'landscape' : 'portrait')",
         "text: tx('手机 · ', 'Phone · ', 'Teléfono · ') + t(ph.land ? 'landscape' : 'portrait')")
h = once(h, "  document.documentElement.lang = lang === 'zh' ? 'zh-Hans' : 'en';",
         "  document.documentElement.lang = { zh: 'zh-Hans', en: 'en', es: 'es' }[lang];")
h = once(h, "  $('#mix').setAttribute('aria-label', lang === 'zh' ? '在常见错误和正确之间切换' : 'Fade between the mistake and the right way');\n  $('#play')",
         "  $('#mix').setAttribute('aria-label', tx('在常见错误和正确之间切换', 'Fade between the mistake and the right way', 'Pasar del error a la forma correcta'));\n  $('#play')")
h = once(h, "const labels=lang==='zh'?['全部','坐姿','站姿','颈部','上肢','躯干']:['All','Seated','Standing','Neck','Upper body','Trunk'];",
         "const labels=tx(['全部','坐着','站着','颈部','上肢','躯干'],['All','Seated','Standing','Neck','Upper body','Trunk'],['Todos','En silla','De pie','Cuello','Tren superior','Tronco']);")
h = once(h, "query.placeholder=lang==='zh'?'搜索动作 / English':'Search exercises / 中文';",
         "query.placeholder=tx('搜索动作 / English','Search exercises / 中文','Buscar ejercicios');")
h = once(h, "filter.setAttribute('aria-label',lang==='zh'?'筛选分类':'Filter category'); chooser.setAttribute('aria-label',lang==='zh'?'选择动作':'Choose exercise');",
         "filter.setAttribute('aria-label',tx('筛选分类','Filter category','Filtrar por categoría')); chooser.setAttribute('aria-label',tx('选择动作','Choose exercise','Elegir ejercicio'));")
h = once(h, "[e.id,e.name.en,e.name.zh].join(' ')", "[e.id,e.name.en,e.name.zh,e.name.es||''].join(' ')")
h = once(h, "new Option(lang==='zh'?'选择动作…':'Choose exercise…','')", "new Option(tx('选择动作…','Choose exercise…','Elegir ejercicio…'),'')")
h = once(h, ".replace('，', lang === 'zh' ? '，' : ', ').replace('。', lang === 'zh' ? '。' : '.');",
         ".replace('，', tx('，', ', ')).replace('。', tx('。', '.'));")
h = once(h, "n.textContent = lang === 'zh' ? '走路的测试横着拍，画面才装得下整段路' : 'Walking tests are filmed in landscape so the whole path fits';",
         "n.textContent = tx('走路的测试横着拍，画面才装得下整段路', 'Walking tests are filmed in landscape so the whole path fits', 'Las pruebas de marcha se graban en horizontal para que quepa todo el recorrido');")
h = once(h, "tk.cmpKeys ? (lang === 'zh' ? '对照着看' : 'Compare') : t('points_title')",
         "tk.cmpKeys ? tx('对照着看', 'Compare', 'Comparar') : t('points_title')")
h = once(h, "tk.cmpKeys ? (lang === 'zh' ? `在“${L(tk.cmpKeys[0])}”和“${L(tk.cmpKeys[1])}”之间切换` : `Fade between “${L(tk.cmpKeys[0])}” and “${L(tk.cmpKeys[1])}”`)",
         "tk.cmpKeys ? tx(`在“${L(tk.cmpKeys[0])}”和“${L(tk.cmpKeys[1])}”之间切换`, `Fade between “${L(tk.cmpKeys[0])}” and “${L(tk.cmpKeys[1])}”`, `Pasar de «${L(tk.cmpKeys[0])}» a «${L(tk.cmpKeys[1])}»`)")
h = once(h, ": (lang === 'zh' ? '在常见错误和正确之间切换' : 'Fade between the mistake and the right way'));",
         ": tx('在常见错误和正确之间切换', 'Fade between the mistake and the right way', 'Pasar del error a la forma correcta'));")
h = once(h, "tk.frameWindow ? (lang === 'zh' ? '只看计时的那一段' : 'Judged over the timed part') : ''",
         "tk.frameWindow ? tx('只看计时的那一段', 'Judged over the timed part', 'Se juzga solo la parte cronometrada') : ''")
h = once(h, """  const zh=lang==='zh';
  $('#teach-auto').textContent=zh?'自动特写':'Auto close-up';
  $('#teach-full').textContent=zh?'全身':'Full body';
  $('#teach-guides').textContent=zh?'动作辅助线':'Motion guides';
  $('#teach-scrub').setAttribute('aria-label',zh?'动作进度':'Motion progress');""",
         """  $('#teach-auto').textContent=tx('自动特写','Auto close-up','Primer plano automático');
  $('#teach-full').textContent=tx('全身','Full body','Cuerpo entero');
  $('#teach-guides').textContent=tx('动作辅助线','Motion guides','Guías del movimiento');
  $('#teach-scrub').setAttribute('aria-label',tx('动作进度','Motion progress','Progreso del movimiento'));""")
h = once(h, "$('#teach-notes-label').textContent=zh?'动作说明':'Movement notes';",
         "$('#teach-notes-label').textContent=tx('动作说明','Movement notes','Notas del movimiento');")
h = once(h, "const zh=lang==='zh', {ref,samples}=teachingPath()", "const {ref,samples}=teachingPath()")
h = once(h, "metric.textContent=zh?`相对起始位 ${deg.toFixed(0)}° · 头部位移 ${cm.toFixed(1)} cm`:`From start ${deg.toFixed(0)}° · head shift ${cm.toFixed(1)} cm`;",
         "metric.textContent=tx(`相对起始位 ${deg.toFixed(0)}° · 头部位移 ${cm.toFixed(1)} cm`,`From start ${deg.toFixed(0)}° · head shift ${cm.toFixed(1)} cm`,`Desde el inicio ${deg.toFixed(0)}° · cabeza desplazada ${cm.toFixed(1).replace('.', ',')} cm`);")
h = once(h, "metric.textContent=zh?`肩点高度变化 左 ${signed(l)} / 右 ${signed(r)} cm`:`Shoulder height change L ${signed(l)} / R ${signed(r)} cm`;",
         "metric.textContent=tx(`肩点高度变化 左 ${signed(l)} / 右 ${signed(r)} cm`,`Shoulder height change L ${signed(l)} / R ${signed(r)} cm`,`Cambio de altura del hombro izq. ${signed(l).replace('.', ',')} / der. ${signed(r).replace('.', ',')} cm`);")
h = once(h, "}else metric.textContent=zh?'青色：左侧 · 橙色：右侧 · 虚线：手腕轨迹':'Teal: left · Orange: right · Dotted: wrist path';",
         "}else metric.textContent=tx('青色：左侧 · 橙色：右侧 · 虚线：手腕轨迹','Teal: left · Orange: right · Dotted: wrist path','Turquesa: izquierda · Naranja: derecha · Punteado: trayecto de la muñeca');")
h = once(h, "  const ink='#126C78', neutral='#806F60', hi='#B96928';",
         "  const ink=colors.guideL||'#126C78', neutral=colors.guideN||'#806F60', hi=colors.guideR||'#B96928';   // lighter in dark mode")
h = once(h, "sage: g('--sage'), gold: g('--gold'), ink: g('--ink'), ink2: g('--ink-2'), paper: g('--paper'), line: g('--line'), stage: g('--stage') };",
         "sage: g('--sage'), gold: g('--gold'), ink: g('--ink'), ink2: g('--ink-2'), paper: g('--paper'), line: g('--line'), stage: g('--stage'),\n"
         "             guideL: g('--guide-l'), guideR: g('--guide-r'), guideN: g('--guide-n') };\n  if (typeof wake === 'function') wake();")

# ---------------------------------------------------------------- the scene: no phone
h = once(h, "const scene = { task: tk, bodies: bodiesAt(state.t), phone: state.tab === 'setup', phoneView: state.tab === 'setup' && state.phoneView,",
         "const scene = { task: tk, bodies: bodiesAt(state.t), phone: false, phoneView: false,   // nothing is filmed here")

# ---------------------------------------------------------------- drawing only when something moves
h = once(h, "  const r = view.getBoundingClientRect(), dpr = Math.min(2, window.devicePixelRatio || 1);",
         "  const r = view.getBoundingClientRect(), dpr = Math.min(LOW_POWER ? 1.5 : 2, window.devicePixelRatio || 1);")
h = once(h, "  if (view.width !== W || view.height !== H) { view.width = W; view.height = H; framing = null; }",
         "  if (view.width !== W || view.height !== H) { view.width = W; view.height = H; framing = null; wake(); }")
old_frame = h[h.index('function frame(now) {'):h.index('\n}\n', h.index('function frame(now) {')) + 3]
new_frame = '''/* Battery: frames are drawn only while something moves (the demo plays, the camera glides to a view, a finger is
   on the figure). When all is still, the last picture stays and no frame is asked for until a touch, a key, a
   setting or a resize wakes the page. The app stops it altogether while the page is not on screen (setActive). */
let raf = 0, active = true, needsDraw = true, LOW_POWER = false;
const settled = () => {
  const near = (a, b, e) => Math.abs(a - b) < e;
  return (goal.az === null || near(Math.atan2(Math.sin(goal.az - cam.az), Math.cos(goal.az - cam.az)), 0, 1e-3))
      && (goal.el === null || near(goal.el, cam.el, 1e-3)) && near(goal.dist, cam.dist, 1e-3)
      && cam.target.every((v, i) => near(v, goal.target[i], 1e-4));
};
function frame(now) {
  raf = 0;
  if (!active || document.hidden) return;
  const raw = Math.min(.05, Math.max(0, now - last) / 1000);
  last = now;
  const tk = task();
  if (state.playing) {
    const before = state.t;
    state.t += raw * (state.slow ? .35 : 1);
    if (tk.cueStop && before < tk.cueStop && state.t >= tk.cueStop) showCue(t('stop'));
    if (state.t >= tk.dur) { state.t -= tk.dur; lastStep = -1; }
  }
  const ease = 1 - Math.pow(.002, raw);
  if (goal.az !== null) { cam.az += Math.atan2(Math.sin(goal.az-cam.az),Math.cos(goal.az-cam.az)) * ease; cam.el += (goal.el - cam.el) * ease; }
  cam.dist += (goal.dist - cam.dist) * ease;
  cam.target = cam.target.map((v, i) => v + (goal.target[i] - v) * ease);
  const busy = state.playing || pointers.size > 0 || !settled();
  if (needsDraw || !busy || now - lastRender >= (LOW_POWER ? 50 : 30)) { lastRender = now; needsDraw = false; draw(); }
  if (busy) raf = requestAnimationFrame(frame);
}
/** Something may have changed: draw again (and keep drawing while it moves). */
function wake() {
  needsDraw = true;
  if (!raf && active && !document.hidden) { last = performance.now(); raf = requestAnimationFrame(frame); }
}
/** The app: false while the page is off screen (another tab, the list, the app in the background). */
function setActive(on) {
  active = !!on;
  if (active) wake(); else if (raf) { cancelAnimationFrame(raf); raf = 0; }
}
'''
h = h.replace(old_frame, new_frame, 1)
assert 'function wake()' in h

# ---------------------------------------------------------------- start-up
h = once(h, """readColors();
applyLang();
aim();""", """let TS = 1;
/** The app's settings: language, appearance, text size, Low Power Mode. Returns true if the words must change. */
function configure(c) {
  c = c || {};
  let words = false;
  if (LANGS.includes(c.lang) && c.lang !== lang) { lang = c.lang; words = true; }
  if (c.theme === 'light' || c.theme === 'dark') document.documentElement.dataset.theme = c.theme;
  if (c.ts !== undefined) TS = clamp(parseFloat(c.ts) || 1, .85, 1.6);
  document.documentElement.style.setProperty('--ts', String(TS));
  if (c.lowPower !== undefined) LOW_POWER = c.lowPower === true || c.lowPower === '1' || c.lowPower === 'true';
  return words;
}
const indexOf = id => TASKS.findIndex(x => x.id === id);
if (!TASKS.length) {
  // No motion data (opened without the app or the preview builder): say so instead of failing.
  document.body.textContent = tx('没有动作数据。', 'No exercise data.', 'No hay datos de ejercicios.');
  throw new Error('exercise-library: window.__MW_LIBRARY__ is missing');
}
configure(CFG);
if (EMBED) $('#hint').dataset.i18n = 'hint_touch';
if (indexOf(CFG.exercise) >= 0) { state.task = indexOf(CFG.exercise); state.cmp = TASKS[state.task].cmp || 'side'; }
if (['setup', 'points'].includes(CFG.tab)) setTab(CFG.tab);
readColors();
applyLang();
aim();""")
h = once(h, "new ResizeObserver(() => resize()).observe($('#app'));\nmatchMedia('(prefers-color-scheme: dark)').addEventListener('change', readColors);\nnew MutationObserver(readColors).observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] });\nrequestAnimationFrame(frame);\n",
         """new ResizeObserver(() => resize()).observe($('#app'));
matchMedia('(prefers-color-scheme: dark)').addEventListener('change', readColors);
new MutationObserver(readColors).observe(document.documentElement, { attributes: true, attributeFilter: ['data-theme'] });
// any touch, key or control wakes the drawing (captured first, so the control's own handler has run by the next frame)
for (const ev of ['pointerdown', 'pointerup', 'pointercancel', 'wheel', 'keydown', 'click', 'input', 'change']) document.addEventListener(ev, wake, { capture: true, passive: true });
document.addEventListener('pointermove', () => { if (pointers.size) wake(); }, { capture: true, passive: true });
document.addEventListener('visibilitychange', () => { if (!document.hidden) wake(); });
wake();
""")
h = once(h, "window.__mw = { state, cam, goal, TASKS, setTab, selectTask, draw, makeBody, computeFraming: () => computeFraming() };",
         """window.__mw = { state, cam, goal, TASKS, setTab, selectTask, draw, makeBody, computeFraming: () => computeFraming(),
  /** The app: new settings, and the exercise to show (each new exercise opens on its Movement tab). */
  configure(c) {
    c = c || {};
    if (configure(c)) applyLang();
    const i = indexOf(c.exercise);
    if (i >= 0 && i !== state.task) { if (state.tab !== 'move') setTab('move'); selectTask(i); }
    if (['move', 'setup', 'points'].includes(c.tab) && c.tab !== state.tab) setTab(c.tab);
    resize(); wake();
  },
  setActive, wake, isDrawing: () => raf !== 0, exerciseCount: () => TASKS.length };""")

out.write_text(h, encoding='utf-8')
print('written', out, len(h), 'bytes')

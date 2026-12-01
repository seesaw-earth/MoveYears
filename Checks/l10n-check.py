#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Localization checks (English, Simplified Chinese, Spanish).

1. Every key passed to tr("…") in the app is in MoveWell/Localizable.xcstrings, translated into
   zh-Hans and es (state "translated", not empty).
2. Each translation has the same placeholders as its key (%@, %lld …, numbered or not; numbered
   ones may be reordered) — a wrong placeholder would crash or garble the text.
3. No visible text is left as a bare literal in SwiftUI (Text("…"), Button("…"), Label("…"),
   navigationTitle("…") …): those would stay English. Brand names use Text(verbatim:).
4. rules.json carries zh, en and es for every rule text, with matching {placeholders}.
5. The English entries equal their keys, and InfoPlist.xcstrings covers the permission prompts, the name under the
   icon (MoveYears; 常动 in Chinese) and the other names Siri answers to.
6. Siri (MoveWell/App/Voice/AppShortcuts.swift). The intents' titles, descriptions, the names of the tests and what Siri
   says are texts of Localizable.xcstrings like any other, in three languages. The phrases are in
   App/Voice/AppShortcuts.xcstrings in the shape Xcode writes: one entry per App Shortcut, keyed by its first phrase,
   each language a set of phrases; the English set is exactly the phrases in the Swift file; every phrase names the
   app; a translated phrase uses only the parameter of its shortcut; at most ten shortcuts.
"""
from pathlib import Path
import json, re, sys

root = Path(__file__).resolve().parents[1]
app = root / 'MoveWell'
langs = ['zh-Hans', 'es']
errors: list[str] = []

def swift_files():
    return sorted(p for p in app.rglob('*.swift'))

STR = r'"((?:[^"\\]|\\.)*)"'
tr_re = re.compile(r'\btr\(\s*' + STR)

def unescape(s: str) -> str:
    return s.encode('utf-8').decode('unicode_escape').encode('latin-1').decode('utf-8') if '\\' in s else s

keys: dict[str, str] = {}
for f in swift_files():
    text = f.read_text()
    for m in tr_re.finditer(text):
        k = unescape(m.group(1))
        if '\\(' in m.group(1):
            errors.append(f'{f.relative_to(root)}: tr() key uses string interpolation: {m.group(1)!r}')
        keys.setdefault(k, str(f.relative_to(root)))

# 6a. The App Intents' own texts: LocalizedStringResource literals, not tr(). Every string literal of the file is one,
# except the phrases (they name the app), the symbol names and what tr() already covered.
intents_path = app / 'App/Voice/AppShortcuts.swift'
intent_phrases: list[list[str]] = []
if intents_path.exists():
    code = '\n'.join(l for l in intents_path.read_text().splitlines() if not l.strip().startswith('//'))
    tr_spans = [m.span() for m in tr_re.finditer(code)]
    for block in re.finditer(r'AppShortcut\(intent: \w+\(\),\s*phrases: \[(.*?)\],\s*shortTitle:', code, re.S):
        intent_phrases.append([m.group(1) for m in re.finditer(STR, block.group(1))])
    for m in re.finditer(STR, code):
        text = m.group(1)
        before = code[max(0, m.start() - 20):m.start()]
        if 'applicationName' in text or before.endswith('systemImageName: ') or any(a <= m.start() < b for a, b in tr_spans):
            continue
        keys.setdefault(unescape(text), 'MoveWell/App/Voice/AppShortcuts.swift')

catalog_path = app / 'Localizable.xcstrings'
if not catalog_path.exists():
    errors.append('MoveWell/Localizable.xcstrings is missing')
    catalog = {'strings': {}}
else:
    catalog = json.loads(catalog_path.read_text())
    if catalog.get('sourceLanguage') != 'en':
        errors.append('Localizable.xcstrings: sourceLanguage must be en')
strings = catalog.get('strings', {})

ph_re = re.compile(r'%(?:(\d+)\$)?(?:l{0,2}|h|q)?([@dDiuUf])|%%')

def placeholders(s: str):
    """Placeholder types by argument position (numbered ones keep their number)."""
    out = {}
    n = 0
    for m in ph_re.finditer(s):
        if m.group(0) == '%%':
            continue
        conv = m.group(2)
        kind = '@' if conv == '@' else ('f' if conv == 'f' else 'd')
        if m.group(1):
            pos = int(m.group(1))
        else:
            n += 1
            pos = n
        out[pos] = kind
    return out

def value(entry, lang):
    loc = entry.get('localizations', {}).get(lang)
    if not loc:
        return None
    unit = loc.get('stringUnit')
    if not unit or unit.get('state') != 'translated':
        return None
    return unit.get('value')

for k, where in sorted(keys.items()):
    entry = strings.get(k)
    if entry is None:
        errors.append(f'missing from catalog: {k!r} ({where})')
        continue
    want = placeholders(k)
    en = value(entry, 'en')
    if en is not None and en != k:
        errors.append(f'en value differs from key: {k!r} → {en!r}')
    for lang in langs:
        v = value(entry, lang)
        if not v:
            errors.append(f'no {lang} translation: {k!r}')
            continue
        got = placeholders(v)
        if got != want:
            errors.append(f'{lang} placeholders {got} ≠ {want}: {k!r} → {v!r}')
        if v.strip() != v and k.strip() == k:
            errors.append(f'{lang} has stray spaces: {k!r} → {v!r}')

# Entries Xcode extracts by itself from plain literals (chart value labels …) are not ours to check.
unused = sorted(k for k in set(strings) - set(keys) if strings[k].get('extractionState') == 'manual')
if unused:
    errors.append(f'{len(unused)} catalog keys are not used by the app, e.g. {unused[:5]}')

# 3. Bare literals in SwiftUI that would stay English.
ui_calls = ['Text', 'Button', 'Label', 'Toggle', 'Picker', 'Section', 'TextField', 'DatePicker', 'Menu', 'Link',
            'NavigationLink', 'LabeledContent', 'ContentUnavailableView', 'ProgressView', 'Stepper', 'SharePreview',
            r'\.navigationTitle', r'\.accessibilityLabel', r'\.accessibilityHint', r'\.accessibilityValue', r'\.alert',
            r'\.confirmationDialog', r'\.help']
literal_re = re.compile(r'(?<![\w.])(' + '|'.join(ui_calls) + r')\(\s*' + STR)
allowed = {'MoveYears', '0.25×', '0.5×', '1×', '2×'}
for f in swift_files():
    for i, line in enumerate(f.read_text().splitlines(), 1):
        if line.strip().startswith('//'):
            continue
        for m in literal_re.finditer(line):
            s = re.sub(r'\\\([^)]*\)', '', m.group(2))
            if re.search(r'[A-Za-z]', s) and m.group(2) not in allowed:
                errors.append(f'{f.relative_to(root)}:{i}: bare UI text {m.group(1)}("{m.group(2)}") — use tr() or verbatim:')

# 4. Rule book languages.
rules = json.loads((app / 'Motor/Resources/rules.json').read_text())
var_re = re.compile(r'\{([a-z_0-9]+)')
for r in rules['rules']:
    for field in ['name', 'message', 'message_expected', 'explain', 'followup', 'abstain_reason']:
        t = r.get(field)
        if not t:
            continue
        for lang in ['zh', 'en', 'es']:
            if not t.get(lang):
                errors.append(f'rules.json {r["id"]}.{field}: no {lang}')
        base = lambda s: {re.sub(r'_(zh|en|es)$', '', v) for v in var_re.findall(s or '')}
        if base(t.get('en')) != base(t.get('es')) or base(t.get('en')) != base(t.get('zh')):
            errors.append(f'rules.json {r["id"]}.{field}: placeholders differ between languages')

# 5. Permission prompts.
info = app / 'InfoPlist.xcstrings'
if not info.exists():
    errors.append('MoveWell/InfoPlist.xcstrings is missing')
else:
    ic = json.loads(info.read_text())['strings']
    for key in ['NSCameraUsageDescription', 'NSPhotoLibraryAddUsageDescription']:
        for lang in ['en'] + langs:
            if not value(ic.get(key, {}), lang):
                errors.append(f'InfoPlist.xcstrings: {key} has no {lang}')
    # The name under the icon, which is also the name Siri answers to; and the other names (Info.plist).
    def any_value(key, lang):
        return ((ic.get(key, {}).get('localizations', {}).get(lang) or {}).get('stringUnit') or {}).get('value')
    for lang, want in [('en', 'MoveYears'), ('es', 'MoveYears'), ('zh-Hans', '常动')]:
        if any_value('CFBundleDisplayName', lang) != want:
            errors.append(f'InfoPlist.xcstrings: CFBundleDisplayName in {lang} is {any_value("CFBundleDisplayName", lang)!r}, not {want!r}')
    import plistlib
    plist = plistlib.loads((app / 'Info.plist').read_bytes())
    names = plist.get('INAlternativeAppNames', [])
    if not 1 <= len(names) <= 3:
        errors.append('Info.plist: INAlternativeAppNames takes one to three names')
    for entry in names:
        for variable in entry.values():
            for lang in ['en'] + langs:
                if not any_value(variable, lang):
                    errors.append(f'InfoPlist.xcstrings: {variable} (a name Siri answers to) has no {lang}')
    for text in [any_value(k, l) or '' for k in ic for l in ['en'] + langs]:
        if 'MoveWell' in text:
            errors.append(f'InfoPlist.xcstrings still says MoveWell: {text!r}')

# 6b. The Siri phrases.
phrases_path = app / 'App/Voice/AppShortcuts.xcstrings'
if intents_path.exists():
    def tokens(p): return sorted(set(re.findall(r'\$\{(\w+)\}', p)))
    def swift_phrase(p):
        return re.sub(r'\\\(\\\.\$(\w+)\)', r'${\1}', p).replace('\\(.applicationName)', '${applicationName}')
    if not phrases_path.exists():
        errors.append('MoveWell/App/Voice/AppShortcuts.xcstrings is missing')
    else:
        pc = json.loads(phrases_path.read_text())['strings']
        if not 1 <= len(intent_phrases) <= 10:
            errors.append(f'{len(intent_phrases)} App Shortcuts: Siri takes at most ten')
        if len(pc) != len(intent_phrases):
            errors.append(f'AppShortcuts.xcstrings has {len(pc)} entries for {len(intent_phrases)} App Shortcuts')
        for raw in intent_phrases:
            want = [swift_phrase(p) for p in raw]
            entry = pc.get(want[0])
            if entry is None:
                errors.append(f'AppShortcuts.xcstrings: no entry keyed by the first phrase {want[0]!r}')
                continue
            allowed_tokens = set(t for p in want for t in tokens(p))
            for lang in ['en'] + langs:
                got = ((entry.get('localizations', {}).get(lang) or {}).get('stringSet') or {}).get('values') or []
                if lang == 'en' and got != want:
                    errors.append(f'AppShortcuts.xcstrings: the English phrases of {want[0]!r} are not those of the Swift file')
                if not got:
                    errors.append(f'AppShortcuts.xcstrings: {want[0]!r} has no {lang} phrases')
                for ph in got:
                    if 'applicationName' not in tokens(ph):
                        errors.append(f'AppShortcuts.xcstrings ({lang}): a phrase must name the app: {ph!r}')
                    if not set(tokens(ph)) <= allowed_tokens or len(tokens(ph)) > 2:
                        errors.append(f'AppShortcuts.xcstrings ({lang}): {ph!r} uses a parameter its shortcut does not have')
                    if "'" in ph or '’' in ph:
                        errors.append(f'AppShortcuts.xcstrings ({lang}): no apostrophe in a phrase: {ph!r}')
                    if ph.strip() != ph or '  ' in ph:
                        errors.append(f'AppShortcuts.xcstrings ({lang}): stray spaces in {ph!r}')
                if lang != 'en' and len(set(got)) != len(got):
                    errors.append(f'AppShortcuts.xcstrings ({lang}): a phrase is repeated under {want[0]!r}')
        every = [ph for e in pc.values() for l in e.get('localizations', {}).values() for ph in (l.get('stringSet') or {}).get('values', [])]
        for lang in ['en'] + langs:
            seen = [ph for e in pc.values() for ph in ((e.get('localizations', {}).get(lang) or {}).get('stringSet') or {}).get('values', [])]
            dup = {ph for ph in seen if seen.count(ph) > 1}
            if dup:
                errors.append(f'AppShortcuts.xcstrings ({lang}): the same phrase for two shortcuts: {sorted(dup)}')

if errors:
    print('\n'.join(errors))
    print(f'FAIL: {len(errors)} localization problems')
    sys.exit(1)
siri = f'; {len(intent_phrases)} Siri shortcuts with their phrases in the three languages' if intent_phrases else ''
print(f'PASS: {len(keys)} texts in English, 简体中文 and Español; rule book in 3 languages; no bare UI text{siri}.')

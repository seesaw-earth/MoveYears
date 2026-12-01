#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""The exchange folder across languages: a folder written by the app's Swift code (Checks/linux/exchange_checks.swift
leaves one where MOVEWELL_EXCHANGE_SAMPLE says) has to be whole for the Python reader (Scripts/read-exchange.py),
which shares nothing with that code but the contract (EXCHANGE_FORMAT.md) — and the reader has to refuse the same
folder once it is damaged: a byte changed, a file missing or added, a diary and a manifest that disagree, another
version.

    python3 Checks/exchange-reader-check.py "<folder written by the Swift writer>"
"""
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
READER = ROOT / 'Scripts' / 'read-exchange.py'


def run(folder):
    r = subprocess.run([sys.executable, str(READER), str(folder)], capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


def main(argv):
    if len(argv) != 1 or not Path(argv[0]).is_dir():
        print(__doc__, file=sys.stderr)
        return 2
    sample = Path(argv[0])
    code, out = run(sample)
    assert code == 0 and 'WHOLE' in out, f'the Swift writer\'s folder is not whole for the Python reader:\n{out}'
    manifest = json.loads((sample / 'manifest.json').read_text(encoding='utf-8'))
    diary = json.loads((sample / 'diary.json').read_text(encoding='utf-8'))
    videos = sorted(f['path'] for f in manifest['files'] if f['role'] == 'video')
    pose = sorted(f['path'] for f in manifest['files'] if f['role'] == 'analysis')
    assert len(videos) >= 2 and pose and any(d['checks'] for d in diary['days']), 'the sample has to hold videos, pose data and a test'

    def edit_json(name, change):
        def apply(folder):
            path = folder / name
            value = json.loads(path.read_text(encoding='utf-8'))
            change(value)
            path.write_text(json.dumps(value, ensure_ascii=False, indent=2), encoding='utf-8')
        return apply

    def flip(folder):
        path = folder / videos[0]
        data = bytearray(path.read_bytes())
        data[len(data) // 2] ^= 0x01
        path.write_bytes(bytes(data))

    def truncate(folder):
        path = folder / videos[0]
        path.write_bytes(path.read_bytes()[:-1])

    def swap_files(d):
        listed = [v for day in d['days'] for v in day['videos'] if v.get('file')]
        listed[0]['file'], listed[1]['file'] = listed[1]['file'], listed[0]['file']

    def touch_diary(folder):
        path = folder / 'diary.json'
        text = path.read_text(encoding='utf-8')
        i = text.index('"title"') + 12                       # one letter of a session's title, the length kept
        path.write_text(text[:i] + ('x' if text[i] != 'x' else 'y') + text[i + 1:], encoding='utf-8')

    # (what is done to a copy, the exit status expected, a word the reader has to say)
    damage = [
        ('one bit of a video changed', flip, 1, 'SHA-256'),
        ('a video one byte short', truncate, 1, 'bytes'),
        ('a pose data file missing', lambda f: (f / pose[0]).unlink(), 1, 'listed and not there'),
        ('a file nobody listed', lambda f: (f / 'videos' / 'extra.mov').write_bytes(b'x'), 1, 'there and not listed'),
        ('the diary changed after the manifest was written', touch_diary, 1, 'SHA-256'),
        ('another major version', edit_json('manifest.json', lambda m: m.update(format='moveyears.exchange/2')), 2, 'moveyears.exchange/1 only'),
        ('no manifest (an unfinished folder)', lambda f: (f / 'manifest.json').unlink(), 2, 'not complete'),
        ('a manifest that is not JSON', lambda f: (f / 'manifest.json').write_text('{'), 2, 'not JSON'),
        ('a day in the manifest that the diary does not have', edit_json('manifest.json', lambda m: m['days'].append('2099-01-01')), 1, 'days'),
        ('counts that do not add up', edit_json('manifest.json', lambda m: m['counts'].update(videos=m['counts']['videos'] + 1)), 1, 'counts.videos'),
        ('"no results" with a test inside', edit_json('manifest.json', lambda m: m['contents'].update(results=False)), 1, 'without results'),
        ('"no videos" with videos inside', edit_json('manifest.json', lambda m: m['contents'].update(videos=False)), 1, 'says it has none'),
        ('a path that leaves the folder', edit_json('manifest.json', lambda m: m['files'][0].update(path='../outside.txt')), 1, 'not a relative path inside'),
        ('a file listed twice', edit_json('manifest.json', lambda m: m['files'].append(dict(m['files'][0]))), 1, 'listed twice'),
        ('an upper-case digest', edit_json('manifest.json', lambda m: m['files'][0].update(sha256=m['files'][0]['sha256'].upper())), 1, 'lowercase hex'),
    ]
    # Changes to diary.json also change its digest; these are judged by the reader's own word for them.
    diary_damage = [
        ('two videos\' files exchanged in the diary', edit_json('diary.json', swap_files), 'does not list as its video'),
        ('a day dropped from the diary', edit_json('diary.json', lambda d: d['days'].pop()), 'exactly the manifest\'s days'),
        ('a date that is not UTC', edit_json('diary.json', lambda d: d['days'][0]['videos'][0].update(recordedAt='2026-11-28T09:00:00+08:00')), 'ISO 8601'),
    ]
    refused = 0
    with tempfile.TemporaryDirectory() as tmp:
        for i, (name, change, status, word) in enumerate(damage + [(n, c, 1, w) for n, c, w in diary_damage]):
            copy = Path(tmp) / f'{i}' / sample.name
            shutil.copytree(sample, copy)
            change(copy)
            code, out = run(copy)
            assert code == status and word in out, f'{name}: the reader should stop with status {status} and say "{word}"; it gave {code}:\n{out}'
            refused += 1
    print(f'exchange: the folder written in Swift is whole for the Python reader (same SHA-256, same days, same files); '
          f'{refused} damaged copies refused, each for its own reason')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))

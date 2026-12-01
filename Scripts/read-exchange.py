#!/usr/bin/env python3
# MoveWell — Copyright (C) 2026 Ziqing Shi
# SPDX-License-Identifier: AGPL-3.0-only
"""Reads and verifies a MoveYears exchange folder (EXCHANGE_FORMAT.md, format moveyears.exchange/1).

    python3 Scripts/read-exchange.py "MoveYears 2026-11-22 to 2026-11-29"          # a summary, or what is wrong
    python3 Scripts/read-exchange.py --json "<folder>"                             # the same as JSON

A reference for whoever reads the folder on another platform: it uses nothing of the app's code, only the contract.
It checks what a reader should check before trusting a folder:
  1. manifest.json is there and says a format this reader knows (another major version is refused, not guessed at);
  2. every file the manifest lists is there, with that size and that SHA-256, and nothing else is in the folder;
  3. diary.json has exactly the manifest's days, oldest first, and every file it names is one the manifest lists
     for that video;
  4. what the manifest says was left out is really not there (no video files without "videos", no test without
     "results", no profile without "person", no pose data without "analysis");
  5. the counts add up, and every date is an ISO 8601 date in UTC.
Exit status 0: the folder is whole. 1: it is not (each reason on its own line). 2: it could not be read at all.
"""
import hashlib
import json
import re
import sys
from pathlib import Path

FORMAT = 'moveyears.exchange/1'
DIARY_FORMAT = 'moveyears.exchange.diary/1'
DAY = re.compile(r'^\d{4}-\d{2}-\d{2}$')
DATE = re.compile(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,9})?Z$')
HEX = re.compile(r'^[0-9a-f]{64}$')
ROLES = {'diary', 'person', 'readme', 'video', 'analysis'}
KINDS = {'exercise', 'check', 'other'}
STATES = {'none', 'partial', 'complete', 'failed'}


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def read(folder: Path):
    """Returns (summary, problems). `summary` is None when the folder cannot be read as an exchange folder."""
    problems = []

    def need(ok, what):
        if not ok:
            problems.append(what)
        return ok

    manifest_path = folder / 'manifest.json'
    if not manifest_path.is_file():
        return None, ['manifest.json is missing: the folder is not complete (it is written last)']
    try:
        manifest = json.loads(manifest_path.read_text(encoding='utf-8'))
    except (ValueError, UnicodeDecodeError) as error:
        return None, [f'manifest.json is not JSON: {error}']
    fmt = manifest.get('format')
    if fmt != FORMAT:
        return None, [f'format {fmt!r}: this reader reads {FORMAT} only']

    for key in ('exportID', 'createdAt', 'app', 'timeZone', 'calendar', 'days', 'contents', 'counts', 'files'):
        need(key in manifest, f'manifest.json has no "{key}"')
    if problems:
        return None, problems
    need(isinstance(manifest['createdAt'], str) and DATE.match(manifest['createdAt']), 'manifest.createdAt is not an ISO 8601 date in UTC')
    days = manifest['days']
    need(isinstance(days, list) and days and all(isinstance(d, str) and DAY.match(d) for d in days), 'manifest.days is not a list of yyyy-MM-dd days')
    need(days == sorted(set(days)), 'manifest.days is not sorted, or names a day twice')
    contents = manifest['contents']
    for key in ('videos', 'analysis', 'results', 'person'):
        need(isinstance(contents.get(key), bool), f'manifest.contents.{key} is not true or false')

    # 2. the files
    listed = {}
    for entry in manifest['files']:
        path = entry.get('path')
        if not need(isinstance(path, str) and path and not path.startswith('/') and '\\' not in path and '..' not in path.split('/'),
                    f'a file\'s path is not a relative path inside the folder: {path!r}'):
            continue
        need(path not in listed, f'{path} is listed twice')
        need(path != 'manifest.json', 'the manifest lists itself')
        need(entry.get('role') in ROLES, f'{path}: unknown role {entry.get("role")!r}')
        need(isinstance(entry.get('sha256'), str) and HEX.match(entry.get('sha256', '')), f'{path}: sha256 is not 64 lowercase hex digits')
        need(isinstance(entry.get('bytes'), int) and entry['bytes'] >= 0, f'{path}: bytes is not a whole number')
        if entry.get('role') in ('video', 'analysis'):
            need(isinstance(entry.get('memoryID'), str), f'{path}: a video or its pose data has no memoryID')
        listed[path] = entry
    present = {p.relative_to(folder).as_posix() for p in folder.rglob('*') if p.is_file()} - {'manifest.json'}
    for path in sorted(set(listed) - present):
        problems.append(f'{path} is listed and not there')
    for path in sorted(present - set(listed)):
        problems.append(f'{path} is there and not listed')
    total = 0
    for path in sorted(set(listed) & present):
        entry, file = listed[path], folder / path
        size = file.stat().st_size
        total += size
        if not need(size == entry.get('bytes'), f'{path}: {size} bytes, the manifest says {entry.get("bytes")}'):
            continue
        need(sha256(file) == entry.get('sha256'), f'{path}: its SHA-256 is not the manifest\'s — it did not arrive whole')
    by_role = {}
    for path, entry in listed.items():
        by_role.setdefault(entry.get('role'), []).append(path)

    # 3. the diary
    need(by_role.get('diary') == ['diary.json'], 'the manifest does not list diary.json as the diary')
    diary = None
    if (folder / 'diary.json').is_file():
        try:
            diary = json.loads((folder / 'diary.json').read_text(encoding='utf-8'))
        except (ValueError, UnicodeDecodeError) as error:
            problems.append(f'diary.json is not JSON: {error}')
    videos, sessions, results, stamps, with_file = 0, 0, 0, 0, 0
    if diary is not None:
        need(diary.get('format') == DIARY_FORMAT, f'diary.json says format {diary.get("format")!r}')
        diary_days = diary.get('days', [])
        need([d.get('date') for d in diary_days] == days, 'diary.json does not have exactly the manifest\'s days, oldest first')
        need(isinstance(diary.get('names', {}).get('exercises'), dict) and isinstance(diary.get('names', {}).get('plans'), dict),
             'diary.json has no names for its exercises and plans')
        named_videos, named_pose = set(), set()
        for day in diary_days:
            date = day.get('date')
            for key in ('stamps', 'planMarks', 'sessions', 'videos', 'checks', 'abilities'):
                need(isinstance(day.get(key), list), f'{date}: "{key}" is not a list')
            stamps += len(day.get('stamps', [])) + len(day.get('planMarks', []))
            sessions += len(day.get('sessions', []))
            results += len(day.get('checks', [])) + len(day.get('abilities', []))
            for video in day.get('videos', []):
                videos += 1
                vid = video.get('id')
                need(video.get('kind') in KINDS, f'{date}: video {vid} has kind {video.get("kind")!r}')
                need(isinstance(video.get('recordedAt'), str) and DATE.match(video.get('recordedAt', '')), f'{date}: video {vid} has no ISO 8601 recordedAt')
                need(isinstance(video.get('memory'), dict) and video['memory'].get('id') == vid, f'{date}: video {vid} does not carry its album entry')
                analysis = video.get('analysis') or {}
                need(analysis.get('state') in STATES, f'{date}: video {vid} has analysis state {analysis.get("state")!r}')
                file = video.get('file')
                if file is not None:
                    with_file += 1
                    entry = listed.get(file)
                    need(entry is not None and entry.get('role') == 'video' and entry.get('memoryID') == vid,
                         f'{date}: video {vid} names {file}, which the manifest does not list as its video')
                    named_videos.add(file)
                for pose in analysis.get('files', []):
                    entry = listed.get(pose)
                    need(entry is not None and entry.get('role') == 'analysis' and entry.get('memoryID') == vid,
                         f'{date}: video {vid} names {pose}, which the manifest does not list as its pose data')
                    named_pose.add(pose)
                if video.get('kind') == 'check':
                    need(contents.get('results') is True, f'{date}: a test\'s video ({vid}) in a folder without results')
        need(named_videos == set(by_role.get('video', [])), 'a video file in the folder belongs to no video of the diary')
        need(named_pose == set(by_role.get('analysis', [])), 'a pose data file in the folder belongs to no video of the diary')

    # 4. what was left out is not there
    if contents.get('videos') is False:
        need(not by_role.get('video'), 'video files in a folder that says it has none')
    if contents.get('analysis') is False:
        need(not by_role.get('analysis'), 'pose data in a folder that says it has none')
    if contents.get('person') is False:
        need(not by_role.get('person'), 'a profile in a folder that says it has none')
    if contents.get('results') is False:
        need(results == 0, 'tests or ability entries in a folder that says it has none')
    need(len(by_role.get('person', [])) <= 1 and all(p == 'person.json' for p in by_role.get('person', [])), 'the profile is not person.json')

    # 5. the counts
    counts = manifest['counts']
    if diary is not None:
        actual = {'days': len(days), 'sessions': sessions, 'videos': videos, 'videoFiles': len(by_role.get('video', [])), 'results': results, 'stamps': stamps}
        for key, value in actual.items():
            need(counts.get(key) == value, f'counts.{key} is {counts.get(key)}, the folder has {value}')
        need(with_file == len(by_role.get('video', [])), 'the diary names another number of video files than the folder holds')

    summary = {
        'format': fmt, 'exportID': manifest['exportID'], 'createdAt': manifest['createdAt'],
        'app': manifest['app'], 'timeZone': manifest['timeZone'], 'days': days, 'contents': contents,
        'counts': counts, 'files': len(listed), 'bytes': total,
    }
    return summary, problems


def main(argv):
    as_json = '--json' in argv
    paths = [a for a in argv if not a.startswith('--')]
    if len(paths) != 1:
        print(__doc__, file=sys.stderr)
        return 2
    folder = Path(paths[0])
    if not folder.is_dir():
        print(f'{folder}: not a folder', file=sys.stderr)
        return 2
    summary, problems = read(folder)
    if as_json:
        print(json.dumps({'summary': summary, 'problems': problems}, ensure_ascii=False, indent=2))
    else:
        if summary:
            c = summary['counts']
            print(f"{summary['format']} · {summary['app'].get('name')} {summary['app'].get('version')} ({summary['app'].get('platform')}) · {summary['createdAt']}")
            print(f"days {summary['days'][0]} … {summary['days'][-1]} ({c['days']}, {summary['timeZone']}): "
                  f"{c['sessions']} sessions, {c['videos']} videos ({c['videoFiles']} files), {c['results']} results, {c['stamps']} stamps")
            print(f"{summary['files']} files, {summary['bytes']} bytes")
        for p in problems:
            print('NOT WHOLE:', p)
        if summary and not problems:
            print('WHOLE: every file is there with its size and SHA-256, and the diary and the manifest agree.')
    if summary is None:
        return 2
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))

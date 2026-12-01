# Data recovery contract

What MoveWell promises about not losing a person's recordings, analyses and results when storage fails, the app is
ended mid-step or work is redone, and how each promise is checked. Plan R-02 and R-04 (Gate A). Code references are to
this tree.

## 1. Promises

| # | Promise | Where | Checked by |
|---|---|---|---|
| P1 | A failed album write is never dropped: the snapshot stays pending (a newer one replaces it) and is retried | `LocalFiles.swift` (AlbumWriter) | reliability: album writes |
| P2 | A recording's files are erased only after the album without it is on disk | `LocalStore.deleteMemory` | store R3 |
| P3 | Analysing again never deletes the earlier analysis first: it is set aside (`previous/<id>/`) with a journal | `AnalysisSafekeeping.swift`, `LocalStore+Analysis.swift` | reliability, store R, R2 |
| P4 | Nothing set aside is deleted until it is verifiably back in place (each file present, same size and SHA-256, none left aside) and the album is on disk — or until a newer **committed generation** whose files exist supersedes it — or its recording is deleted | `restoreEarlierAnalysis`, `abandonKeeping`, `AnalysisSafekeeping.recovery` | reliability: faults, crash points; store R5 |
| P5 | A rollback that fails is an error, not a cleanup: the journal and every file still aside stay; the video is listed in `keptAnalysisProblems`, is not analysed again until resolved, and its page says so with Retry | `setAside` (`rollbackIncomplete`), `putBack`, `MemoryDetailView` | T02 (reliability, store R5) |
| P6 | A journal is checked before anything moves: readable version (1 or 2), this memory's ID, plain unique file names, identities matching the files. Otherwise it is left alone | `AnalysisSafekeeping.problem`, `status` | reliability: journals that cannot be used |
| P7 | Putting back first checks every kept file is available — in the folder unchanged, or already back with the same bytes — and only then changes files; otherwise `missing` / `changed`, nothing moved | `putBack` | reliability: lost and changed files |
| P8 | Setting aside counts only once the cleared album is on disk and the journal says *staged*; if either fails, the earlier analysis is put back at once | `keepEarlierAnalysis` | T03 (store R5) |
| P9 | After a termination at any single file operation of a re-analysis, two launches leave either the earlier analysis whole, or the new one whole, or the earlier one whole in its kept folder for the re-analysis still to come — never neither — and the second launch changes nothing | `recoverKeptAnalyses` | T10 (reliability: 23 + 14 termination points) |
| P10 | A touchscreen result is never saved as complete without its raw touches; the person can retry, or keep it marked `traceMissing` | `TouchEvidence.commit`, `TouchTestView` | T08 (reliability) |
| P11 | A trial that was interrupted, or stopped without a tester's judgement, is neither a value nor "not able": it is kept and shown, but never scored, never 0 points, never the one that counts | `CheckSummary.eligible`, `scored`, `counts`, `TestSessions.counted` | reliability: formal results |

## 2. The kept-analysis journal

`previous/<memory id>/journal.json`, written atomically before any file moves. Version 2 adds each kept file's size
and SHA-256 (`artifacts`) and the record's analysis generation (`generation`); version 1 journals are still read
(existence checks only).

| State | Meaning | At launch |
|---|---|---|
| staging | files being moved aside; the album may still hold the earlier results | put everything back |
| staged | moved aside, the album cleared on disk; the new analysis pending or running | keep — unless the album holds a newer committed generation with its files (drop), or the same generation as kept (put back) |
| restoring | the new analysis failed, or setting aside could not be finished | finish putting it back |

`Memory.analysisGeneration` is a new UUID each time a quick pass or a migration commits. "Newer" means a different
generation, not merely that the album shows some analysis; for records from before generations the state machine
decides (staged + results = newer, as before).

## 3. Testing it

- `Checks/linux/reliability_faults.swift` replaces `AnalysisSafekeeping.fileSystem` with a fault-injecting one: a move
  that fails, a reverse move that fails too, a journal write that fails, a move that fails while putting back, and a
  termination after the *k*-th change for every *k* of a failing and a working re-analysis, each followed by two
  launches on a working disk.
- `Checks/linux/store_main.swift` R5 runs the real `LocalStore`: album.json unwritable while the re-analysis starts
  (T03), and a set-aside whose rollback fails (T02), then a retry on a working disk.
- Only temporary folders are used; no real album is touched.

## 4. Not covered yet

- A full device disk, and power loss on a device (the checks simulate both).
- The versioned `AnalysisRun` store (plan §8.1): this contract keeps one earlier analysis, only while a new one runs.
  The detail pass after the quick pass has no rollback (it adds to the new quick pass).
- Backups, imports and archive security (plan §8.2): no archive import exists yet.

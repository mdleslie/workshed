# Arkive Files Script Improvements — Design

**Date:** 2026-12-09  
**File:** `arkive_files.sh`  
**Approach:** Minimal patch (Approach 1)

## Goal

Improve the archive/move job so each run is easier to audit: timed, counted, cleans duplicate sources, and writes a fresh timestamped log.

## Requirements

1. **Duration** — Measure wall-clock time from start to completion; show in terminal and log.
2. **Move count** — Count successful moves (including conflict renames).
3. **Delete skipped duplicates** — When source and dest share name + size, delete the source file (keep vault copy), and log the source path.
4. **Separate totals** — Report `Moved` and `Duplicates removed` separately (also `Errors` for failed moves).
5. **Log rotation** — New timestamped log file each run; keep old logs indefinitely.
6. **Dual output** — Summary (and run messages) go to both terminal and the run’s log file.

## Non-goals

- No refactor into functions (can revisit later).
- No automatic pruning of old logs.
- No changes to age threshold (`-mtime +30`), paths, or rsync flags beyond what’s needed for the above.

## Behavior

### Logging

- Create `$LOGDIR` if missing (unchanged).
- Each run opens:  
  `$LOGDIR/move_logs_YYYY-MM-DD_HHMMSS.log`
- Add a small `log()` helper that writes the same line to stdout and appends to that run’s log (`tee -a` or equivalent).
- Pre-flight failures (missing dirs) also write to the new run log when possible, then exit.

### Duplicate handling (Logic A)

- Same name + same size at destination:
  - Log that the source is being removed as a duplicate (include source relative path).
  - `rm` the source file.
  - Increment **Duplicates removed**.
  - Do not touch the vault/destination file.

### Successful move

- Unchanged copy path: rsync → verify dest exists → `rm` source.
- Increment **Moved** on success.
- On verify failure: log error, increment **Errors**, leave source in place.

### Conflict rename (Logic B)

- Unchanged rename logic; successful copy+delete counts as **Moved**.

### Counters and subshell

- Replace `find … | while` with process substitution:  
  `while … done < <(find …)`  
  so counters live in the parent shell.

### Summary (terminal + log)

At end of a successful job:

```
Moved: N
Duplicates removed: N
Errors: N
Duration: Xh Ym Zs
```

Duration format can be human-readable (hours/minutes/seconds from elapsed seconds).

## Implementation notes

- Record `START_EPOCH=$(date +%s)` near the top after pre-flight; compute elapsed at the end.
- Initialize `moved=0`, `dupes_removed=0`, `errors=0` before the loop.
- Keep existing collision-check and rsync safety check structure; only change skip branch to delete + count, and add instrumentation around the loop.

## Testing (manual)

- Dry-ish checks on a small fixture tree if available; otherwise review paths carefully before first live run.
- Confirm: new timestamped log created; duplicate source deleted and counted; move counted; duration printed to terminal and present in log.

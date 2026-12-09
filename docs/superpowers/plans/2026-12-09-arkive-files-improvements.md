# Arkive Files Improvements Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** Update `arkive_files.sh` so each run uses a timestamped log, deletes duplicate sources, and prints move/dupe/error counts plus duration to both the terminal and the log.

**Architecture:** Minimal patch to the existing single bash script. Add a `log()` helper for dual stdout+logfile output, switch the `find` pipeline to process substitution so counters survive, change Logic A to delete the source duplicate, and print a summary block at the end.

**Tech Stack:** Bash, `find`, `rsync`, `stat`, `tee`, `date`

## Global Constraints

- Keep existing `SOURCE_DIR`, `DEST_DIR`, `LOGDIR`, `-mtime +30`, and rsync flags (`-t --no-perms --no-owner --no-group`).
- Do not refactor into multiple functions beyond a small `log()` helper.
- Do not prune old log files.
- Dual output for run messages and the final summary (terminal + that run’s log).
- Separate totals: Moved, Duplicates removed, Errors.
- Only commit when the user explicitly asks (user git rule); skip commit steps unless requested.

---

## File Structure

- Modify: `arkive_files.sh` — sole implementation file (config, preflight, loop, summary).
- Spec reference: `docs/superpowers/specs/2026-12-09-arkive-files-improvements-design.md`

---

### Task 1: Timestamped log + dual-output helper + timing/counters scaffold

**Files:**
- Modify: `arkive_files.sh` (configuration through preflight / start of job)
- Test: `bash -n arkive_files.sh`

**Interfaces:**
- Consumes: existing `LOGDIR`, `SOURCE_DIR`, `DEST_DIR`
- Produces: `LOGFILE` as `$LOGDIR/move_logs_YYYY-MM-DD_HHMMSS.log`; `log()` writing to stdout and `$LOGFILE`; `START_EPOCH`; `moved`, `dupes_removed`, `errors` initialized to `0`

- [x] **Step 1: Replace fixed logfile with a timestamped path and add `log()`**

Near the top of `arkive_files.sh`, change configuration / preflight to:

```bash
#!/bin/bash

# --- CONFIGURATION ---
SOURCE_DIR="/mnt/LandingDrive/Drop Folder"
DEST_DIR="/mnt/repo/Vault/Temp"
LOGDIR="/home/david/logs/arkive"

# --- PRE-FLIGHT ---
mkdir -p "$LOGDIR"
LOGFILE="$LOGDIR/move_logs_$(date +%Y-%m-%d_%H%M%S).log"

log() {
    echo "$@" | tee -a "$LOGFILE"
}

if [ ! -d "$SOURCE_DIR" ] || [ ! -d "$DEST_DIR" ]; then
    log "$(date): ERROR - Drives not mounted or paths incorrect."
    exit 1
fi

START_EPOCH=$(date +%s)
moved=0
dupes_removed=0
errors=0

log "$(date): Starting Smart Move Job (Files > 30 days old)..."
log "Log file: $LOGFILE"
```

Leave the existing loop body as-is for this step (still using `>> "$LOGFILE"` and the old pipeline is OK until Task 2).

- [x] **Step 2: Syntax-check the script**

Run: `bash -n /home/david/Projects/workshed/arkive_files.sh`

Expected: no output, exit code `0`.

- [x] **Step 3: Commit (only if user asked)**

```bash
git add arkive_files.sh
git commit -m "$(cat <<'EOF'
Add timestamped arkive log and dual-output helper.

EOF
)"
```

---

### Task 2: Process substitution, duplicate source deletion, and per-file counters

**Files:**
- Modify: `arkive_files.sh` (the logic loop)
- Test: `bash -n arkive_files.sh`; optional fixture dry-run below

**Interfaces:**
- Consumes: `log`, `moved`, `dupes_removed`, `errors` from Task 1
- Produces: Logic A deletes source and increments `dupes_removed`; successful moves increment `moved`; failed verifies increment `errors`; loop runs in parent shell via process substitution

- [x] **Step 1: Replace the pipeline loop and Logic A; wire counters and `log()`**

Replace from `# --- THE LOGIC LOOP ---` through `done` with:

```bash
# --- THE LOGIC LOOP ---
while IFS= read -r -d '' rel_path; do

    SOURCE_FILE="$SOURCE_DIR/$rel_path"
    DEST_FILE="$DEST_DIR/$rel_path"
    DEST_PARENT=$(dirname "$DEST_FILE")

    # Create destination folder structure if missing
    mkdir -p "$DEST_PARENT"

    # Define the final destination path (default)
    FINAL_DEST="$DEST_FILE"

    # --- COLLISION CHECKING ---
    if [ -f "$DEST_FILE" ]; then

        s_size=$(stat -c%s "$SOURCE_FILE")
        d_size=$(stat -c%s "$DEST_FILE")

        # LOGIC A: Same Name + Same Size = delete source (keep vault copy)
        if [ "$s_size" -eq "$d_size" ]; then
            log "Duplicate removed from source: $rel_path"
            rm "$SOURCE_FILE"
            dupes_removed=$((dupes_removed + 1))
            continue

        # LOGIC B: Same Name + Different Size = RENAME
        else
            filename=$(basename "$rel_path")
            extension="${filename##*.}"
            filename_no_ext="${filename%.*}"

            if [ "$filename" == "$extension" ]; then extension=""; dot=""; else dot="."; fi

            count=1
            new_name="${filename_no_ext}_$(printf "%04d" $count)${dot}${extension}"
            new_dest="$DEST_PARENT/$new_name"

            while [ -f "$new_dest" ]; do
                count=$((count + 1))
                new_name="${filename_no_ext}_$(printf "%04d" $count)${dot}${extension}"
                new_dest="$DEST_PARENT/$new_name"
            done

            log "Conflict (Size Mismatch). Renaming to $new_name"
            FINAL_DEST="$new_dest"
        fi
    fi

    # --- EXECUTION: MANUAL COPY AND DELETE ---
    # We use rsync to copy because it's robust, but we handle deletion ourselves.
    # -t: Preserve time (try to)
    # --no-perms --no-owner --no-group: Don't fight the NAS over ownership

    rsync -t --no-perms --no-owner --no-group "$SOURCE_FILE" "$FINAL_DEST" 2>/dev/null

    # SAFETY CHECK: Only delete source if destination file now exists
    if [ -f "$FINAL_DEST" ]; then
        rm "$SOURCE_FILE"
        moved=$((moved + 1))
    else
        log "ERROR: Failed to move $rel_path"
        errors=$((errors + 1))
    fi

done < <(find "$SOURCE_DIR" -type f -mtime +30 -printf "%P\0")
```

- [x] **Step 2: Syntax-check**

Run: `bash -n /home/david/Projects/workshed/arkive_files.sh`

Expected: no output, exit code `0`.

- [x] **Step 3: Optional fixture sanity check (does not use production mounts)**

If production mounts are unavailable or you want a safe check, temporarily point paths at a fixture (edit only for the test run, or export overrides if you extract vars). Manual fixture procedure:

```bash
FIX=/tmp/arkive_fixture_$$
mkdir -p "$FIX/source/sub" "$FIX/dest/sub"
# Old enough for -mtime +30: touch then set mtime back
echo same > "$FIX/source/sub/dup.txt"
echo same > "$FIX/dest/sub/dup.txt"
echo only-src > "$FIX/source/sub/new.txt"
touch -d '40 days ago' "$FIX/source/sub/dup.txt" "$FIX/source/sub/new.txt"
```

Then, for a one-off test, run a copy of the script with `SOURCE_DIR`/`DEST_DIR`/`LOGDIR` set to `$FIX/source`, `$FIX/dest`, `$FIX/logs` (edit those three lines for the test invocation). After the test:

- `$FIX/source/sub/dup.txt` should be gone; `$FIX/dest/sub/dup.txt` remains
- `$FIX/source/sub/new.txt` should be gone; `$FIX/dest/sub/new.txt` exists
- Log under `$FIX/logs/move_logs_*.log` shows duplicate + move lines
- Summary (Task 3) should show Moved: 1, Duplicates removed: 1

Clean up: `rm -rf "$FIX"`

If mounts are present and fixture editing is skipped, rely on Step 2 plus Task 3 verification.

- [x] **Step 4: Commit (only if user asked)**

```bash
git add arkive_files.sh
git commit -m "$(cat <<'EOF'
Delete duplicate arkive sources and count moves in parent shell.

EOF
)"
```

---

### Task 3: End-of-run summary with duration

**Files:**
- Modify: `arkive_files.sh` (replace the trailing “Job finished” echoes)
- Test: `bash -n arkive_files.sh`

**Interfaces:**
- Consumes: `START_EPOCH`, `moved`, `dupes_removed`, `errors`, `log`
- Produces: human-readable duration and summary lines on terminal and in `$LOGFILE`

- [x] **Step 1: Replace the finish block**

Replace the current ending:

```bash
echo "$(date): Job finished." >> "$LOGFILE"
echo "-------------------------------------" >> "$LOGFILE"
```

with:

```bash
END_EPOCH=$(date +%s)
elapsed=$((END_EPOCH - START_EPOCH))
hours=$((elapsed / 3600))
mins=$(((elapsed % 3600) / 60))
secs=$((elapsed % 60))

log "$(date): Job finished."
log "Moved: $moved"
log "Duplicates removed: $dupes_removed"
log "Errors: $errors"
log "Duration: ${hours}h ${mins}m ${secs}s"
log "-------------------------------------"
```

- [x] **Step 2: Syntax-check and confirm full script shape**

Run: `bash -n /home/david/Projects/workshed/arkive_files.sh`

Expected: exit code `0`.

Quick review checklist against the spec:

1. New log path each run: `move_logs_YYYY-MM-DD_HHMMSS.log`
2. Duplicate same-size → delete source, count `dupes_removed`, log source path
3. Successful move → count `moved`
4. Failed verify → count `errors`, source kept
5. Summary + duration via `log()` (terminal + file)
6. Process substitution so counters persist

- [x] **Step 3: Commit (only if user asked)**

```bash
git add arkive_files.sh
git commit -m "$(cat <<'EOF'
Report arkive run duration and separate move/dupe/error totals.

EOF
)"
```

---

## Spec coverage (self-review)

| Spec requirement | Task |
|---|---|
| Duration start→end, terminal + log | Task 1 (`START_EPOCH`) + Task 3 |
| Count files moved | Task 2 |
| Delete skipped duplicates from source; log source | Task 2 Logic A |
| Separate Moved / Duplicates removed (+ Errors) | Task 2 + Task 3 |
| Timestamped log per run; keep old logs | Task 1 |
| Dual output | Task 1 `log()` |
| Process substitution for counters | Task 2 |
| No function refactor beyond `log()` | All tasks |
| Preserve paths / mtime / rsync flags | All tasks |

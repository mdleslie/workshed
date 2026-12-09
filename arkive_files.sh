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

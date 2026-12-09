#!/bin/bash
set -o pipefail # REQUIRED: Ensures failed updates aren't masked by 'tee'

START_TIME=$SECONDS
SLEEP=1

mkdir -p "$HOME/logs"

# Ensure user-local tools (pipx, bun) are visible when run via /usr/bin/update.sh
export PATH="$HOME/.local/bin:$HOME/.bun/bin:$PATH"

now=$(date +"%Y-%m-%d %H:%M:%S")
log_file="$HOME/logs/update_log.txt"
update_summary="$HOME/logs/update_summary_$(date +"%Y%m%d_%H%M%S").txt"
FAILED_MANAGERS=()

# Log rotation
if [ -f "$log_file" ]; then
    mv "$log_file" "${log_file}.1"
fi

# Function to log and display messages
log_and_display() {
    timestamp=$(date +"%Y-%m-%d %H:%M:%S")
    level=$1
    message="$timestamp: [$level] $2"
    echo "$message" | lolcat 2>/dev/null || echo "$message"
    echo "$message" >> "$log_file"
    logger -p "user.${level,,}" "$2"
}

# Keep sudo alive for the whole script (long-running steps can otherwise
# let the sudo timestamp expire, causing an unexpected password prompt mid-run)
cache_sudo() {
    (while true; do sudo -n true; sleep 60; kill -0 "$$" 2>/dev/null || exit; done) 2>/dev/null &
    SUDO_KEEPALIVE_PID=$!
    trap '[ -n "${SUDO_KEEPALIVE_PID:-}" ] && kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true' EXIT
}

# Wrapper function for error handling
run_update() {
    local name=$1
    local cmd=$2
    log_and_display INFO "Starting $name..."

    # Raw output goes to the log file via tee; summary file gets a clean status.
    if eval "$cmd" 2>&1 | tee -a "$log_file"; then
        log_and_display INFO "$name completed successfully."
        echo "✅ $name: SUCCESS" >> "$update_summary"
    else
        log_and_display ERROR "$name failed."
        FAILED_MANAGERS+=("$name")
        echo "❌ $name: FAILED" >> "$update_summary"
    fi
    sleep "$SLEEP"
}

# --- Pre-flight Checks ---

if [ -f /var/run/reboot-required ]; then
    log_and_display WARNING "A system reboot is pending. Continuing updates anyway — reboot when convenient."
fi

# Sudo Refresh - Do this BEFORE disk check in case df needs elevated perms on some systems
log_and_display INFO "Refreshing sudo credentials..."
sudo -v || { log_and_display ERROR "Sudo failed. Exiting."; exit 1; }
cache_sudo

# Disk Space Check — warn only so routine updates aren't blocked on smaller roots
available_space_gb=$(df "/" --output=avail -BG | tail -1 | sed 's/[^0-9]//g')
if [ "$available_space_gb" -lt 5 ]; then
    log_and_display WARNING "Low disk space on root: ${available_space_gb}GB free. Updates may fail — clean up soon."
elif [ "$available_space_gb" -lt 15 ]; then
    log_and_display WARNING "Root has ${available_space_gb}GB free (under 15GB). Continuing anyway."
fi

# --- Update Execution ---

# 1. System Repos (APT — noninteractive conf handling for unattended runs)
run_update "System Upgrade (APT)" "sudo DEBIAN_FRONTEND=noninteractive apt-get update -y && sudo DEBIAN_FRONTEND=noninteractive apt-get full-upgrade -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold"

# 2. Flatpak
run_update "Flatpak (Updates)" "flatpak update -y"

# 3. Snap (optional — Pop may not ship snapd; skip cleanly if absent)
if command -v snap >/dev/null 2>&1; then
    run_update "Snap (Refresh)" "sudo snap refresh"
else
    log_and_display INFO "snap not installed — skipping Snap refresh."
fi

# 4. Pipx
if command -v pipx >/dev/null 2>&1; then
    run_update "Pipx (Apps)" "pipx upgrade-all"
else
    log_and_display INFO "pipx not installed — skipping."
fi

# 5. Bun
if command -v bun >/dev/null 2>&1; then
    run_update "Bun (Upgrade)" "bun upgrade"
else
    log_and_display INFO "bun not installed — skipping."
fi

# 6. Pop!_OS Release Check
# Deliberately check-only — never auto-run a release upgrade from this script.
# Log the raw output every time for humans; also surface a clear notice when
# pop-upgrade reports a new version is available.
if command -v pop-upgrade >/dev/null 2>&1; then
    log_and_display INFO "Checking for Pop!_OS release upgrade..."
    release_check_output=$(pop-upgrade release check 2>&1)
    if grep -q "New version available: true" <<< "$release_check_output"; then
        log_and_display INFO "A Pop!_OS release upgrade is available — review and upgrade manually when ready."
    fi
    echo "$release_check_output" >> "$log_file"
    echo "$release_check_output"
    echo "--- Pop!_OS Release Check ---" >> "$update_summary"
    echo "$release_check_output" >> "$update_summary"
else
    log_and_display WARNING "pop-upgrade not found — skipping OS release check."
fi

# --- Maintenance & Cleanup ---
log_and_display INFO "Running system maintenance..."

# Repair Flatpaks only if the flatpak update above actually failed
if [[ " ${FAILED_MANAGERS[*]} " == *" Flatpak (Updates) "* ]]; then
    run_update "Flatpak Repair" "sudo flatpak repair"
else
    log_and_display INFO "Skipping Flatpak repair (no failure detected)."
fi

# Cleanup apt and Flatpak
log_and_display INFO "Removing orphaned packages..."
sudo DEBIAN_FRONTEND=noninteractive apt-get autoremove -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold >> "$log_file" 2>&1
flatpak uninstall --unused -y >> "$log_file" 2>&1

# Clear stale downloaded package cache (autoremove doesn't do this)
log_and_display INFO "Clearing apt package cache..."
sudo apt-get autoclean -y >> "$log_file" 2>&1

# COSMIC & Firmware
log_and_display INFO "Logging COSMIC Component Versions..."
echo "--- COSMIC Package Versions ---" >> "$update_summary"
dpkg -l | grep cosmic | awk '{print $2, $3}' >> "$update_summary"

log_and_display INFO "Checking for Firmware Updates..."

# Refresh metadata (failure here is non-fatal — device may be offline)
if ! sudo fwupdmgr refresh --force >> "$log_file" 2>&1; then
    log_and_display WARNING "fwupdmgr refresh failed (metadata). Continuing to update check."
fi

# Install firmware updates; pipe 'yes' to defeat telemetry prompts.
# Temporarily disable pipefail: `yes` exits 141 (SIGPIPE) when fwupdmgr finishes,
# which would otherwise look like a failure. Use fwupdmgr's own exit status:
#   0 = updated, 2 = nothing to do, anything else = real failure.
set +o pipefail
yes | sudo fwupdmgr update -y >> "$log_file" 2>&1
fwupd_rc=${PIPESTATUS[1]:-1}
set -o pipefail

case "$fwupd_rc" in
    0)
        log_and_display INFO "Firmware update completed successfully."
        echo "✅ Firmware (fwupdmgr): SUCCESS" >> "$update_summary"
        ;;
    2)
        log_and_display INFO "Firmware: no updates available."
        echo "✅ Firmware (fwupdmgr): NOTHING TO DO" >> "$update_summary"
        ;;
    *)
        log_and_display ERROR "Firmware update failed (exit $fwupd_rc)."
        FAILED_MANAGERS+=("Firmware (fwupdmgr)")
        echo "❌ Firmware (fwupdmgr): FAILED" >> "$update_summary"
        ;;
esac

# --- Finalization ---

TOTAL_SECONDS=$((SECONDS - START_TIME))
ELAPSED_TIME=$(printf '%dh:%dm:%ds\n' $((TOTAL_SECONDS/3600)) $((TOTAL_SECONDS%3600/60)) $((TOTAL_SECONDS%60)))

log_and_display INFO "Update summary saved to $update_summary"
log_and_display INFO "Total Duration: $ELAPSED_TIME"

if [ ${#FAILED_MANAGERS[@]} -eq 0 ]; then
    log_and_display INFO "ALL updates completed successfully! 🎉"
    echo "$now - Success (Duration: $ELAPSED_TIME)" >> "$HOME/logs/update_audit.txt"
else
    log_and_display ERROR "The following managers failed: ${FAILED_MANAGERS[*]}"
    echo "$now - Failed: ${FAILED_MANAGERS[*]} (Duration: $ELAPSED_TIME)" >> "$HOME/logs/update_audit.txt"
fi

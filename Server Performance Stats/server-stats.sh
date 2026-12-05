#!/usr/bin/env bash
#
# server-stats.sh - basic server performance statistics for Linux.
#
# Reports: CPU usage, memory, disk, top 5 processes by CPU and memory,
# plus OS version, uptime, load average, logged in users and failed logins.
#
# Usage: ./server-stats.sh
# Run as root to include failed login attempts from lastb / auth logs.

set -u
export LC_ALL=C

if [ "$(uname -s)" != "Linux" ]; then
    echo "This script only supports Linux (needs /proc)." >&2
    exit 1
fi

header() {
    printf '\n==== %s ====\n' "$1"
}

# Convert a byte count to a human readable string (e.g. 1.5G).
human() {
    awk -v b="$1" 'BEGIN {
        split("B K M G T P", u, " ")
        i = 1
        while (b >= 1024 && i < 6) { b /= 1024; i++ }
        printf (i == 1 ? "%d%s" : "%.1f%s"), b, u[i]
    }'
}

# Print "Used / Free / Total" lines given total and used in bytes.
usage_block() {
    local total=$1 used=$2
    awk -v t="$total" -v u="$used" 'BEGIN {
        f = t - u
        if (t > 0) { up = u * 100 / t; fp = f * 100 / t } else { up = 0; fp = 0 }
        printf "Used : %s (%.1f%%)\n", "__U__", up
        printf "Free : %s (%.1f%%)\n", "__F__", fp
        printf "Total: %s\n", "__T__"
    }' | sed -e "s/__U__/$(human "$used")/" \
             -e "s/__F__/$(human $((total - used)))/" \
             -e "s/__T__/$(human "$total")/"
}

cpu_usage() {
    header "Total CPU Usage"
    local user1 nice1 sys1 idle1 iow1 irq1 sirq1 steal1
    local user2 nice2 sys2 idle2 iow2 irq2 sirq2 steal2
    read -r _ user1 nice1 sys1 idle1 iow1 irq1 sirq1 steal1 _ < /proc/stat
    sleep 1
    read -r _ user2 nice2 sys2 idle2 iow2 irq2 sirq2 steal2 _ < /proc/stat

    local idle_all1=$((idle1 + iow1))
    local idle_all2=$((idle2 + iow2))
    local total1=$((user1 + nice1 + sys1 + idle_all1 + irq1 + sirq1 + steal1))
    local total2=$((user2 + nice2 + sys2 + idle_all2 + irq2 + sirq2 + steal2))
    local dt=$((total2 - total1))
    local di=$((idle_all2 - idle_all1))

    awk -v dt="$dt" -v di="$di" -v n="$(grep -c '^processor' /proc/cpuinfo)" 'BEGIN {
        busy = (dt > 0) ? (dt - di) * 100 / dt : 0
        printf "CPU usage (1s sample): %.1f%% used, %.1f%% idle  [%d core(s)]\n", busy, 100 - busy, n
    }'
}

memory_usage() {
    header "Memory Usage"
    local total_kb avail_kb
    total_kb=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
    avail_kb=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)
    if [ -z "$avail_kb" ]; then
        # Very old kernels have no MemAvailable.
        avail_kb=$(awk '/^(MemFree|Buffers|Cached):/ {s += $2} END {print s}' /proc/meminfo)
    fi
    usage_block $((total_kb * 1024)) $(((total_kb - avail_kb) * 1024))
}

disk_usage() {
    header "Disk Usage (local filesystems)"
    # Sum real block devices once each (bind mounts / btrfs subvolumes repeat a device).
    local totals
    totals=$(df -kPl 2>/dev/null | awk 'NR > 1 && $1 ~ /^\/dev\// && !seen[$1]++ {t += $2; u += $3} END {printf "%d %d", t * 1024, u * 1024}')
    # shellcheck disable=SC2086
    set -- $totals
    if [ "${1:-0}" -eq 0 ]; then
        echo "No local disks found."
        return
    fi
    usage_block "$1" "$2"
}

top_cpu() {
    header "Top 5 Processes by CPU"
    printf '%-8s %-12s %6s %6s  %s\n' PID USER %CPU %MEM COMMAND
    ps -eo pid=,user=,pcpu=,pmem=,comm= | sort -k3 -nr | head -5 |
        awk '{printf "%-8s %-12s %6s %6s  %s\n", $1, $2, $3, $4, $5}'
}

top_mem() {
    header "Top 5 Processes by Memory"
    printf '%-8s %-12s %6s %6s  %s\n' PID USER %CPU %MEM COMMAND
    ps -eo pid=,user=,pcpu=,pmem=,comm= | sort -k4 -nr | head -5 |
        awk '{printf "%-8s %-12s %6s %6s  %s\n", $1, $2, $3, $4, $5}'
}

os_info() {
    header "OS Version"
    if [ -r /etc/os-release ]; then
        # shellcheck disable=SC1091
        . /etc/os-release
        echo "OS    : ${PRETTY_NAME:-${NAME:-unknown}}"
    fi
    echo "Kernel: $(uname -r) ($(uname -m))"
    echo "Host  : $(hostname)"
}

uptime_info() {
    header "Uptime & Load Average"
    local secs d h m
    secs=$(cut -d. -f1 /proc/uptime)
    d=$((secs / 86400)); h=$((secs % 86400 / 3600)); m=$((secs % 3600 / 60))
    echo "Uptime : ${d}d ${h}h ${m}m"
    awk '{printf "Load   : %s (1m)  %s (5m)  %s (15m)\n", $1, $2, $3}' /proc/loadavg
}

users_info() {
    header "Logged In Users"
    if command -v who >/dev/null 2>&1 && [ -n "$(who)" ]; then
        who
    else
        echo "No users logged in."
    fi
}

failed_logins() {
    header "Failed Login Attempts"
    if [ "$(id -u)" -ne 0 ]; then
        echo "Run as root to see failed login attempts."
        return
    fi
    local count=""
    if command -v lastb >/dev/null 2>&1 && [ -s /var/log/btmp ]; then
        count=$(lastb 2>/dev/null | grep -vc -e '^btmp' -e '^$')
        echo "Failed logins (btmp): $count"
        return
    fi
    local log
    for log in /var/log/auth.log /var/log/secure; do
        if [ -r "$log" ]; then
            echo "Failed SSH passwords ($log): $(grep -c 'Failed password' "$log")"
            return
        fi
    done
    if command -v journalctl >/dev/null 2>&1; then
        echo "Failed SSH passwords (journal, last 24h): $(journalctl --since '24 hours ago' 2>/dev/null | grep -c 'Failed password')"
        return
    fi
    echo "No failed login source found."
}

echo "Server stats for $(hostname) - $(date '+%Y-%m-%d %H:%M:%S %Z')"
cpu_usage
memory_usage
disk_usage
top_cpu
top_mem
os_info
uptime_info
users_info
failed_logins

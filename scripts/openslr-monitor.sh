#!/bin/bash
# Append one line of server health to a CSV; run every minute on clumsy by
# openslr-monitor.timer. Meant for deciding later whether the limits in
# config/clumsy-limits.conf need to change. It stops recording DAYS days
# after its first run (about 3-4 MB of CSV); to record another period,
# remove /var/lib/openslr-monitor/started. View with:
#
#     column -s, -t < /var/log/openslr-monitor/status.csv | tail -n 30
#
# Columns (counts are since the previous sample, i.e. per minute):
#   time            local time of the sample
#   load1           1-minute load average
#   io_full         % of the last 60 s in which all tasks were stalled on I/O
#   mem_full        same for memory reclaim
#   downloads       OpenSLR /resources/ requests in progress, HTTP/2 streams included
#                   (mod_qos's counter for QS_CondLocRequestLimitMatch)
#   busy            open connections, all sites (mod_qos's QS_AllConn, which switches
#                   QS_SrvMaxConnPerIP on)
#   mbit_s          outgoing traffic of all network interfaces except lo (all sites)
#   dl_done         OpenSLR downloads that finished (200/206)
#   dl_503          OpenSLR downloads refused by the download limit
#   ip_refused      connections refused by the per-IP limit (QS_SrvMaxConnPerIP, all sites)
#   ip_refused_ips  distinct client IPs among those
#   web_ms          time to render https://openslr.org/1/ (or "timeout")

set -uo pipefail

OUT=${OUT:-/var/log/openslr-monitor/status.csv}
STATE=${STATE:-/var/lib/openslr-monitor}
LOG_DIR=${LOG_DIR:-/var/log/apache2}
ACCESS_LOGS=(openslr.org.access.log openslr.trmal.access.log)
# Per-IP refusals happen before the host name is known, so for all sites they
# are logged by the first vhost of the port: 000-default (80), 001-openslr.trmal.net (443).
REFUSAL_LOGS=(error.log openslr.trmal.error.log)
QOS_URL=http://127.0.0.1/qos-status?auto
DAYS=${DAYS:-31}

now=$(date +%s)
[ -f "$STATE/started" ] || echo "$now" > "$STATE/started"
[ $((now - $(cat "$STATE/started"))) -lt $((DAYS * 86400)) ] || exit 0

psi() {  # <io|memory> -> "full avg60" value
    awk '/^full/ { sub(/.*avg60=/, ""); sub(/ .*/, ""); print; f = 1 } END { if (!f) print "NA" }' \
        "/proc/pressure/$1" 2>/dev/null || echo NA
}

new_lines() {  # <log file>: print what was appended since the previous call
    local path="$LOG_DIR/$1" offset_file="$STATE/$1.offset" size offset
    [ -r "$path" ] || return 0
    size=$(stat -c %s "$path"); offset=$(cat "$offset_file" 2>/dev/null || echo "$size")
    [ "$size" -lt "$offset" ] && offset=0   # rotated
    tail -c +"$((offset + 1))" "$path" | head -c "$((size - offset))"
    echo "$size" > "$offset_file"
}

load1=$(cut -d' ' -f1 /proc/loadavg)

# mod_qos's own counters: server-status does not list HTTP/2 streams as busy workers.
# b;<server>;<port>;QS_CondLocRequestLimitMatch;100[^/resources/]: 42
# b;<server>;<port>;QS_AllConn: 57
read -r downloads busy < <(curl -s -m 10 "$QOS_URL" | awk -F': ' '
    /;QS_CondLocRequestLimitMatch;.*resources/ && $2 + 0 > dl { dl = $2 + 0 }
    /;QS_AllConn:/ && $2 + 0 > busy { busy = $2 + 0 }
    END { print dl + 0, busy + 0 }')

# Interface counters rather than Apache's "Total kBytes", which only grows when
# a request finishes and so lumps a long download into a single minute.
tx=$(for n in /sys/class/net/*/statistics/tx_bytes; do [[ $n == */lo/* ]] || cat "$n"; done |
    awk '{ s += $1 } END { printf "%d", s }')
mbit=NA
if [ -f "$STATE/tx_bytes" ]; then
    read -r prev_tx prev_t < "$STATE/tx_bytes"
    if [ "$tx" -ge "$prev_tx" ] && [ "$now" -gt "$prev_t" ]; then   # not after a reboot
        mbit=$(( (tx - prev_tx) * 8 / (now - prev_t) / 1000000 ))
    fi
fi
echo "$tx $now" > "$STATE/tx_bytes"
rm -f "$STATE/kbytes"   # left over from the previous version

read -r dl_done dl_503 < <(for log in "${ACCESS_LOGS[@]}"; do new_lines "$log"; done |
    awk '$7 ~ /^\/resources\// { if ($9 == 200 || $9 == 206) ok++; else if ($9 == 503) no++ }
         END { print ok + 0, no + 0 }')

# mod_qos(031): access denied, QS_SrvMaxConnPerIP rule: max=4, concurrent connections=5, c=1.2.3.4
# After 20 refusals of an IP only every 20th is logged: "..., message repeated 20 times, c=1.2.3.4"
read -r ip_refused ip_refused_ips < <(for log in "${REFUSAL_LOGS[@]}"; do new_lines "$log"; done |
    awk '/mod_qos\(031\)/ { n += match($0, /repeated [0-9]+/) ? substr($0, RSTART + 9, RLENGTH - 9) : 1
                            ip = $NF; sub(/^c=/, "", ip); ips[ip] = 1 }
         END { print n + 0, length(ips) }')

web=$(curl -sk -o /dev/null -m 20 -w '%{http_code} %{time_total}' \
    --resolve openslr.org:443:127.0.0.1 https://openslr.org/1/)
if [ "${web%% *}" = 200 ]; then web_ms=$(awk -v t="${web#* }" 'BEGIN { printf "%d", t * 1000 }'); else web_ms=timeout; fi

[ -s "$OUT" ] || echo "time,load1,io_full,mem_full,downloads,busy,mbit_s,dl_done,dl_503,ip_refused,ip_refused_ips,web_ms" > "$OUT"
echo "$(date '+%F %H:%M'),$load1,$(psi io),$(psi memory),$downloads,$busy,$mbit,$dl_done,$dl_503,$ip_refused,$ip_refused_ips,$web_ms" >> "$OUT"

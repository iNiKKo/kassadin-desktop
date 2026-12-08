#!/usr/bin/env bash
set -euo pipefail

STATE_FILE="$HOME/.local/state/kassadin-bench.json"
BASE_FILE="$HOME/.local/state/kassadin-bench-baseline.json"
TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT
BOOST_SCRIPT="$(dirname "$(readlink -f "$0")")/kassadin-boost.py"
mkdir -p "$HOME/.local/state"

BOOST_WAS_ON=$(python3 "$BOOST_SCRIPT" status 2>/dev/null | python3 -c "import sys,json; print('1' if json.load(sys.stdin).get('active') else '0')" 2>/dev/null || echo "0")
ROOT_WAS_ON=$(python3 "$BOOST_SCRIPT" status 2>/dev/null | python3 -c "import sys,json; print('1' if json.load(sys.stdin).get('root_boosted') else '0')" 2>/dev/null || echo "0")

echo "=========================================================="
echo " KASSADIN // LATENCYMON 3-TAKE INTERLEAVED A/B BENCHMARK"
echo "=========================================================="
sudo -v

run_phase() {
    local LABEL="$1"
    local OUT_JSON="$2"

    echo ""
    echo "----------------------------------------------------------"
    echo " $LABEL"
    echo "----------------------------------------------------------"
    local VM_BEFORE VM_AFTER CYC_OUT BPF_OUT GW IFACE GW_PING INET_PING PW_MS GOV EPP CPU_MHZ GPU_DPM
    VM_BEFORE=$(awk '/^(pgmajfault|pswpin|pswpout) /{printf "%s=%s ", $1, $2}' /proc/vmstat)
    CYC_OUT=$(sudo cyclictest --default-system -Sp90 -m -i 500 -D 4s -q 2>&1 || true)
    VM_AFTER=$(awk '/^(pgmajfault|pswpin|pswpout) /{printf "%s=%s ", $1, $2}' /proc/vmstat)

    BPF_OUT=$(sudo bpftrace -q -e '
tracepoint:irq:irq_handler_entry { @irq_start[cpu] = (int64)nsecs; @irq_name[cpu] = str(args->name); }
tracepoint:irq:irq_handler_exit /@irq_start[cpu] > 0/ {
    $d = ((int64)nsecs - @irq_start[cpu]) >> 10;
    if ($d >= 0 && $d < 1000000) {
        @irq_max_us[@irq_name[cpu]] = max($d);
    }
    $u1 = delete(@irq_start, cpu); $u2 = delete(@irq_name, cpu);
}
tracepoint:irq:softirq_entry { @sirq_start[cpu, args->vec] = (int64)nsecs; }
tracepoint:irq:softirq_exit /@sirq_start[cpu, args->vec] > 0/ {
    $d = ((int64)nsecs - @sirq_start[cpu, args->vec]) >> 10;
    if ($d >= 0 && $d < 1000000) {
        @softirq_max_us[args->vec] = max($d);
    }
    $u3 = delete(@sirq_start, (cpu, args->vec));
}
tracepoint:sched:sched_wakeup { @qtime[args->pid] = (int64)nsecs; }
tracepoint:sched:sched_switch /@qtime[args->next_pid] > 0/ {
    $d = ((int64)nsecs - @qtime[args->next_pid]) >> 10;
    if ($d > 50 && $d < 1000000 && args->next_pid > 0) { @sched_delay_max_us[args->next_comm] = max($d); }
    $u4 = delete(@qtime, args->next_pid);
}
tracepoint:block:block_rq_issue { @disk_start[args->dev, args->sector] = (int64)nsecs; }
tracepoint:block:block_rq_complete /@disk_start[args->dev, args->sector] > 0/ {
    $d = ((int64)nsecs - @disk_start[args->dev, args->sector]) >> 10;
    if ($d >= 0 && $d < 5000000) { @disk_max_us = max($d); }
    $u5 = delete(@disk_start, (args->dev, args->sector));
}
interval:s:4 {
    printf("\n--- MAX HARDWARE IRQ DURATION (us) ---\n");
    print(@irq_max_us);
    printf("\n--- MAX SOFTIRQ DURATION (us) ---\n");
    print(@softirq_max_us);
    printf("\n--- TOP SCHEDULER WAKEUP DELAY >50us BY APP (us) ---\n");
    print(@sched_delay_max_us);
    printf("\n--- MAX DISK I/O LATENCY (us) ---\n");
    print(@disk_max_us);
    exit();
}
END {
    clear(@irq_start); clear(@irq_name); clear(@sirq_start); clear(@qtime); clear(@disk_start);
    clear(@irq_max_us); clear(@softirq_max_us); clear(@sched_delay_max_us); clear(@disk_max_us);
}
' 2>&1 || true)

    GW=$(ip route show default 2>/dev/null | awk '/default/ {print $3; exit}')
    GW_PING=""
    if [ -n "${GW:-}" ]; then
        GW_PING=$(ping -c 15 -i 0.1 -q "$GW" 2>/dev/null | tail -n 2 | tr '\n' ' ' || true)
    fi
    INET_PING=$(ping -c 15 -i 0.1 -q 1.1.1.1 2>/dev/null | tail -n 2 | tr '\n' ' ' || true)

    PW_MS="0"
    if command -v pw-metadata >/dev/null 2>&1; then
        PW_Q=$(pw-metadata -n settings 2>/dev/null | awk -F"'" '/clock\.force-quantum/{fq=$4} /clock\.quantum/{q=$4} END{if(fq+0>0) print fq+0; else if(q+0>0) print q+0; else print 0}')
        PW_R=$(pw-metadata -n settings 2>/dev/null | awk -F"'" '/clock\.rate/{r=$4} END{print r+0}')
        if [ "${PW_Q:-0}" -gt 0 ] && [ "${PW_R:-0}" -gt 0 ]; then
            PW_MS=$(python3 -c "print(round($PW_Q / $PW_R * 1000, 2))")
        fi
    fi
    GOV=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo "?")
    EPP=$(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null || echo "?")
    GPU_DPM=$(cat /sys/class/drm/card*/device/power_dpm_force_performance_level 2>/dev/null | head -n1 || echo "?")

    export CYC_OUT BPF_OUT GW_PING INET_PING VM_BEFORE VM_AFTER PW_MS OUT_JSON GOV EPP GPU_DPM
    python3 - << 'PYEOF'
import json, os, re, time

def parse_vm(s):
    return {k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", s)}

vb = parse_vm(os.environ.get("VM_BEFORE", ""))
va = parse_vm(os.environ.get("VM_AFTER", ""))
maj_faults = max(0, va.get("pgmajfault", 0) - vb.get("pgmajfault", 0))

cyc = os.environ.get("CYC_OUT", "")
mins, avgs, maxs = [], [], []
for m in re.finditer(r"Min:\s*(\d+)\s+Act:\s*\d+\s+Avg:\s*(\d+)\s+Max:\s*(\d+)", cyc):
    mins.append(int(m.group(1))); avgs.append(int(m.group(2))); maxs.append(int(m.group(3)))

bpf = os.environ.get("BPF_OUT", "")
def max_in_section(sec_header, ignore_prefix=()):
    m = re.search(re.escape(sec_header) + r"(.*?)(?:\n---|\Z)", bpf, re.S)
    if not m:
        return 0
    vals = []
    for k, v in re.findall(r"\[([^\]]+)\]:\s*(\d+)\s*$", m.group(1), re.M):
        if any(k.startswith(p) for p in ignore_prefix):
            continue
        vals.append(int(v))
    return max(vals) if vals else 0

irq_max = max_in_section("--- MAX HARDWARE IRQ DURATION (us) ---")
sirq_max = max_in_section("--- MAX SOFTIRQ DURATION (us) ---")
sched_max = max_in_section("--- TOP SCHEDULER WAKEUP DELAY >50us BY APP (us) ---", ignore_prefix=("migration/", "kworker/"))
disk_m = re.search(r"@disk_max_us:\s*(\d+)", bpf)
disk_max = int(disk_m.group(1)) if disk_m else 0

def ping_avg(s):
    m = re.search(r"min/avg/max/mdev\s*=\s*[\d.]+/([\d.]+)/", s)
    return float(m.group(1)) if m else 0.0

data = {
    "ts": int(time.time()),
    "min_us": min(mins) if mins else 0,
    "avg_us": round(sum(avgs) / len(avgs), 1) if avgs else 0.0,
    "max_us": max(maxs) if maxs else 0,
    "irq_max_us": irq_max,
    "sirq_max_us": sirq_max,
    "sched_max_us": sched_max,
    "disk_max_us": disk_max,
    "gw_avg_ms": ping_avg(os.environ.get("GW_PING", "")),
    "inet_avg_ms": ping_avg(os.environ.get("INET_PING", "")),
    "pw_ms": float(os.environ.get("PW_MS", "0") or 0),
    "maj_faults": maj_faults,
}
with open(os.environ["OUT_JSON"], "w") as f:
    json.dump(data, f)
print(f"  cpu={data['avg_us']}us (max {data['max_us']}us) | irq={irq_max}us | sirq={sirq_max}us | sched={sched_max}us | disk={disk_max}us | gw={data['gw_avg_ms']}ms | inet={data['inet_avg_ms']}ms | pw={data['pw_ms']}ms | gov={os.environ['GOV']} epp={os.environ['EPP']} dpm={os.environ['GPU_DPM']}")
PYEOF
}

for i in 1 2 3; do
    if [ "$BOOST_WAS_ON" = "1" ] || [ "$i" -gt 1 ]; then
        python3 "$BOOST_SCRIPT" off >/dev/null 2>&1 || true
    fi
    sudo python3 "$BOOST_SCRIPT" --revert-root >/dev/null 2>&1 || true
    sleep 2.5
    run_phase "TAKE $i/3 // BEFORE (GAME BOOST OFF)" "$TMP_DIR/base_$i.json"

    python3 "$BOOST_SCRIPT" start 0 SYSTEM ultra keep >/dev/null 2>&1 || true
    sudo python3 "$BOOST_SCRIPT" --apply-root >/dev/null 2>&1 || true
    sleep 3
    run_phase "TAKE $i/3 // AFTER (GAME BOOST ON)" "$TMP_DIR/boost_$i.json"
done

# Restore initial state
if [ "$BOOST_WAS_ON" = "0" ]; then
    python3 "$BOOST_SCRIPT" off >/dev/null 2>&1 || true
fi
if [ "$ROOT_WAS_ON" = "0" ]; then
    sudo python3 "$BOOST_SCRIPT" --revert-root >/dev/null 2>&1 || true
fi

export TMP_DIR BASE_FILE STATE_FILE
python3 - << 'PYEOF'
import json, os, time

tmp = os.environ["TMP_DIR"]
def avg_runs(prefix):
    runs = [json.load(open(os.path.join(tmp, f"{prefix}_{i}.json"))) for i in (1, 2, 3)]
    keys = ["min_us", "avg_us", "max_us", "irq_max_us", "sirq_max_us", "sched_max_us", "disk_max_us", "gw_avg_ms", "inet_avg_ms", "pw_ms", "maj_faults"]
    out = {"ts": int(time.time())}
    for k in keys:
        vals = [r.get(k, 0) for r in runs]
        avg = sum(vals) / len(vals)
        out[k] = round(avg, 3 if "ms" in k and k != "pw_ms" else (2 if k == "pw_ms" else 1))
    return out

base = avg_runs("base")
cur = avg_runs("boost")
with open(os.environ["BASE_FILE"], "w") as f:
    json.dump(base, f)
with open(os.environ["STATE_FILE"], "w") as f:
    json.dump(cur, f)

print("\n============= 3-TAKE AVG: BEFORE (OFF) vs AFTER (BOOST) =============")
rows = [
    ("CPU Jitter Avg", "avg_us", "us"),
    ("CPU Jitter Max", "max_us", "us"),
    ("Max Hard IRQ", "irq_max_us", "us"),
    ("Max SoftIRQ", "sirq_max_us", "us"),
    ("Max App Sched", "sched_max_us", "us"),
    ("Max Disk I/O", "disk_max_us", "us"),
    ("Gateway Ping Avg", "gw_avg_ms", "ms"),
    ("Internet Ping Avg", "inet_avg_ms", "ms"),
    ("PipeWire Latency", "pw_ms", "ms"),
]
for label, k, unit in rows:
    b = base.get(k, 0)
    a = cur.get(k, 0)
    if b > 0:
        pct = ((a - b) / b) * 100.0
        delta = f"{pct:+.1f}%"
    elif a == 0:
        delta = "0.0%"
    else:
        delta = "--"
    print(f"  {label:<18} {str(b)+unit:>11}  ->  {str(a)+unit:<11} ({delta})")
print("=====================================================================")
PYEOF

echo ""
read -rp "3-Take A/B Benchmark complete. Press Enter to close..."

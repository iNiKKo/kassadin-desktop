#!/usr/bin/env bash
set -euo pipefail

STATE_FILE="$HOME/.local/state/kassadin-bench.json"
mkdir -p "$HOME/.local/state"

echo "=========================================================="
echo " KASSADIN // LATENCYMON BENCHMARK (cyclictest + bpftrace)"
echo "=========================================================="
echo ""
echo "[1/2] Running 8s real-time jitter benchmark (cyclictest)..."
CYC_OUT=$(sudo cyclictest -Sp90 -m -i 500 -D 8s -q 2>&1 || true)
echo "$CYC_OUT"

# Parse Min / Avg / Max across all threads
SUMMARY=$(python3 -c '
import re, sys, json, time
txt = sys.stdin.read()
mins, avgs, maxs = [], [], []
for m in re.finditer(r"Min:\s*(\d+)\s+Act:\s*\d+\s+Avg:\s*(\d+)\s+Max:\s*(\d+)", txt):
    mins.append(int(m.group(1)))
    avgs.append(int(m.group(2)))
    maxs.append(int(m.group(3)))
res = {
    "ts": int(time.time()),
    "min_us": min(mins) if mins else 0,
    "avg_us": round(sum(avgs)/len(avgs), 1) if avgs else 0,
    "max_us": max(maxs) if maxs else 0,
}
print(json.dumps(res))
' <<< "$CYC_OUT")
echo "$SUMMARY" > "$STATE_FILE"
echo "Saved score: $SUMMARY"

echo ""
echo "[2/2] Running 8s eBPF LatencyMon trace (IRQ + SoftIRQ + Scheduler Delay)..."
sudo bpftrace -q -e '
tracepoint:irq:irq_handler_entry { @irq_start[cpu] = (uint64)nsecs; @irq_name[cpu] = str(args->name); }
tracepoint:irq:irq_handler_exit /@irq_start[cpu] > 0/ {
    $d = ((uint64)nsecs - @irq_start[cpu]) / 1000;
    if ($d < 1000000) {
        @irq_max_us[@irq_name[cpu]] = max($d);
        @irq_cnt[@irq_name[cpu]] = count();
    }
    delete(@irq_start, cpu); delete(@irq_name, cpu);
}
tracepoint:irq:softirq_entry { @sirq_start[cpu, args->vec] = (uint64)nsecs; }
tracepoint:irq:softirq_exit /@sirq_start[cpu, args->vec] > 0/ {
    $d = ((uint64)nsecs - @sirq_start[cpu, args->vec]) / 1000;
    if ($d < 1000000) {
        @softirq_max_us[args->vec] = max($d);
    }
    delete(@sirq_start, (cpu, args->vec));
}
tracepoint:sched:sched_wakeup { @qtime[args->pid] = (uint64)nsecs; }
tracepoint:sched:sched_switch /@qtime[args->next_pid] > 0/ {
    $d = ((uint64)nsecs - @qtime[args->next_pid]) / 1000;
    if ($d > 50 && $d < 1000000) { @sched_delay_max_us[args->next_comm] = max($d); }
    delete(@qtime, args->next_pid);
}
interval:s:8 {
    printf("\n--- MAX HARDWARE IRQ DURATION (us) ---\n");
    print(@irq_max_us);
    printf("\n--- MAX SOFTIRQ DURATION (us) ---\n");
    print(@softirq_max_us);
    printf("\n--- TOP SCHEDULER WAKEUP DELAY >50us BY APP (us) ---\n");
    print(@sched_delay_max_us);
    clear(@irq_start); clear(@irq_name); clear(@sirq_start); clear(@qtime);
    clear(@irq_max_us); clear(@irq_cnt); clear(@softirq_max_us); clear(@sched_delay_max_us);
    exit();
}
'

echo ""
read -rp "Benchmark complete. Press Enter to close..."

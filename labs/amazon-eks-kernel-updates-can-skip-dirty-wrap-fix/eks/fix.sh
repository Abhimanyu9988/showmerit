#!/usr/bin/env bash
# The fix: the fixed kernel is installed (reproduce.sh's unlocked-advisory step), and a reboot makes it run.
#  1. Standard AL2023 (a repository check): fresh img17 containers (amazonlinux:2023.12.20261217.0, before the fix) with
#     --releasever=latest (img17-latest-1, -2) and with the advisory's --releasever 2023.12.20261218 (img17-adv-1, -2).
#  2. Both EKS AL2023 nodes: the lock put back at the builds now installed (`dnf versionlock add kernel6.12`), then one reboot
#     per node, one node at a time: drained (exit status printed), rebooted, timed from the reboot command until Kubernetes
#     reports it Ready with a new boot ID, uncordoned, and uname -r read on the host once the host's boot ID matches. Then the
#     next node.
#  3. Splunk: the Splunk OTel Collector agent's cpu.utilization points for each node, the same SignalFlow query over the 120 s
#     before its reboot command and the 120 s after Ready, and the first point after Ready (10 s resolution).
# Clock: the runner allows each script 14 minutes (840 s). Usual: lock and repository pods ~60 s; each reboot ~150 s (drain
# capped at 60 s, Ready at 240 s, uname at 150 s); Splunk read 165 s after the last Ready: ~9 minutes. Time left is printed
# before each reboot and the Splunk read. node-b's reboot needs 400 s left, or the run fails and says so. If the last window
# can't reach Splunk in time, that node's after-reboot Splunk values print null, never a cut count.
# Fixed when every img17 container offers the fixed kernel6.12, and (on the AL2023 nodes) both nodes run it after the reboot.
# Splunk values are measured, not gated, because Splunk's lag can change a count.
set -uo pipefail
cd "$(dirname "$0")"
. ./lib.sh
. ./splunk.sh

start_clock 840 not_fixed

aws eks update-kubeconfig --name "$(terraform output -raw cluster_name)" --region "$AWS_REGION" >/dev/null || fail "could not write kubeconfig"
for v in SPLUNK_REALM SPLUNK_API_TOKEN; do [ -n "${!v:-}" ] || fail "$v is not set"; done
[ -s nodes.txt ] && [ -s al2023.txt ] || fail "reproduce.sh left no node list"
AL=$(cat al2023.txt)
host_ready "$(cap 120 720)"

echo "== 1. Standard AL2023: img17 with --releasever=latest and --releasever $ADVISORY_REL, fresh containers"
{ repo_runs latest "$(cap 240 600)" img17-1 img17-2 & repo_runs adv "$(cap 240 600)" img17-1 img17-2 & wait; } > repo-fix.log 2>&1 &
repo_job=$!

echo "== 2. EKS AL2023 nodes: the lock put back at the builds now installed"
node_relock() {   # node label: into fix-<label>.txt; never calls fail (runs in the background)
  local l=$1 n pkg
  n=$(cat "name-$l.txt"); pkg=$(sed -n 's/^STATE .*\bpkg=\([^ ]*\).*/\1/p' "node-$l.txt" | tail -1)
  {
    echo "--- $l ($n), package $pkg"
    echo "\$ dnf versionlock add $pkg"
    hx "$n" 90 dnf -q versionlock add "$pkg" 2>&1 | tail -3 | cut -c1-200
    echo "$pkg lines in dnf versionlock list: $(hx "$n" 90 dnf -q versionlock list 2>/dev/null | grep -c "^$pkg-[0-9]")"
    echo "rpm -q $pkg: $(hx "$n" 20 rpm -q "$pkg" | tr '\n' ' '); running: $(hx "$n" 20 uname -r)"
    echo "dnf needs-restarting -r: $(hx "$n" 60 dnf -q needs-restarting -r 2>&1 | tail -1 | cut -c1-160)"
  } > "fix-$l.txt" 2>&1
}
if [ "$AL" = 1 ]; then
  node_relock node-a & node_relock node-b &
  wait $(jobs -p | grep -v "^$repo_job$") 2>/dev/null
  for l in node-a node-b; do cat "fix-$l.txt"; done
else
  echo "node steps skipped: not Amazon Linux 2023 nodes (the free rehearsal on kind)"
fi
wait "$repo_job"; grep -v '^$' repo-fix.log || true

echo "== 3. One reboot per node, one node at a time"
reboot_node() {   # node label: drain, reboot, time until Ready with a new boot ID, uncordon, read uname -r
  local l=$1 n b0 t b i got run=""
  n=$(cat "name-$l.txt"); b0=$(boot_id "$n")
  echo "$l: $(remaining)s left in this script; boot ID before $b0; Splunk host properties: $(host_props "$n")"
  timeout 70 kubectl drain "$n" --ignore-daemonsets --delete-emptydir-data --force --timeout=60s > "drain-$l.txt" 2>&1
  echo "$l: kubectl drain exit $? ($(grep -E 'drained|error' "drain-$l.txt" | head -1 | cut -c1-140))"
  t=$(date +%s); echo "$t" > "rebooted-$l.txt"
  hx "$n" 30 systemd-run --on-active=3 --unit=hero-reboot /usr/bin/systemctl reboot 2>&1 | tail -1 | cut -c1-160
  for i in $(seq 1 48); do
    b=$(boot_id "$n")
    if [ -n "$b" ] && [ "$b" != "$b0" ] && [ "$(node_ready "$n")" = True ]; then date +%s > "ready-$l.txt"; break; fi
    sleep 5
  done
  kubectl uncordon "$n" >/dev/null 2>&1
  [ -s "ready-$l.txt" ] || { echo "$l: not Ready with a new boot ID after $(( $(date +%s) - t ))s"; return 0; }
  echo "$l: reboot command at $(date -u -d "@$t" +%H:%M:%S) UTC, Ready with boot ID $(boot_id "$n") at +$(( $(cat "ready-$l.txt") - t ))s"
  for i in $(seq 1 10); do
    got=$(hx "$n" 10 sh -c 'echo "$(cat /proc/sys/kernel/random/boot_id) $(uname -r)"' 2>/dev/null)
    [ -n "$got" ] && [ "${got%% *}" = "$(boot_id "$n")" ] && { run=${got#* }; break; }
    sleep 5
  done
  echo "$run" > "after-$l.txt"
  echo "$l: uname -r on the host (host boot ID ${got%% *}): ${run:-none}; Kubernetes reports kernel $(kubectl get node "$n" -o jsonpath='{.status.nodeInfo.kernelVersion}')"
}
if [ "$AL" = 1 ]; then
  reboot_node node-a
  [ "$(remaining)" -ge 400 ] || fail "only $(remaining)s left before node-b's reboot, not enough for it and its Splunk window"
  reboot_node node-b
  kubectl get nodes -o custom-columns='NAME:.metadata.name,OS:.status.nodeInfo.osImage,KERNEL:.status.nodeInfo.kernelVersion,BOOT:.status.nodeInfo.bootID'
else
  echo "reboot skipped: not Amazon Linux 2023 nodes"
fi

echo "== 4. Splunk: cpu.utilization points per node, 120 s before the reboot and 120 s after Ready"
last=0
for f in ready-*.txt; do [ -s "$f" ] && [ "$(cat "$f")" -gt "$last" ] && last=$(cat "$f"); done
[ "$last" = 0 ] && last=$(( $(date +%s) - 165 ))
w=$(( last + 120 + 45 - $(date +%s) ))
echo "waiting ${w}s for the last 120 s window to reach Splunk; $(remaining)s left in this script"
cut=0; [ $(( $(remaining) - 40 )) -lt "$w" ] && { cut=1; echo "the last window can't reach Splunk in time: its after-reboot values print null"; }
[ "$w" -gt 0 ] && sleep "$(cap "$w" 40)"

echo "== 5. Results"
ok=1
for mode in latest adv; do
  for r in img17-1 img17-2; do
    v=$(repo_field "$mode-$r" newest); f=$(is_fixed kernel6.12 "${v#kernel6.12-}")
    echo "img17-$mode-${r#img17-} $(image_of "$r") \$ $(repo_field "$mode-$r" command): $v"
    measure image_releasever_kernel_fixed "img17-$mode-${r#img17-}" "$f"
    [ "$f" = 1 ] || ok=0
  done
done
if [ "$AL" = 1 ]; then
  for l in node-a node-b; do
    n=$(cat "name-$l.txt"); pkg=$(sed -n 's/^STATE .*\bpkg=\([^ ]*\).*/\1/p' "node-$l.txt" | tail -1)
    after=$(cat "after-$l.txt" 2>/dev/null)
    echo "$l: running after the reboot: ${after:-none} (the fix for $pkg: $(fixed_of "$pkg"))"
    measure node_running_fixed_after_reboot "$l" "$(is_fixed "$pkg" "$after")"
    [ "$(is_fixed "$pkg" "$after")" = 1 ] || ok=0
    if [ -s "ready-$l.txt" ]; then
      t=$(cat "rebooted-$l.txt"); r=$(cat "ready-$l.txt")
      echo "$l: reboot command to Ready with a new boot ID: $(( r - t ))s"
      measure node_reboot_to_ready_s "$l" "$(( r - t ))"
      read -r p0 s0 _ <<<"$(sf_points "$n" "$(( t - 120 ))")"
      read -r p1 s1 first <<<"$(sf_points "$n" "$r")"
      [ "$cut" = 1 ] && [ "$r" = "$last" ] && { p1=null; first=null; }
      echo "$l: Splunk cpu.utilization, k8s.node.name=$n: $p0 points in $s0 10 s slots in the 120 s before the reboot command; $p1 points in $s1 slots in the 120 s after Ready; first point $first s after Ready"
      measure splunk_points_120s "$l-before" "$p0"
      measure splunk_points_120s "$l-after" "$p1"
      measure splunk_first_point_after_ready_s "$l" "$first"
      echo "$l: Splunk host properties now: $(host_props "$n")"
    else
      ok=0
    fi
  done
else
  n=$(head -1 nodes.txt)
  read -r p1 s1 first <<<"$(sf_points "$n" "$(( $(date +%s) - 165 ))")"
  echo "rehearsal: Splunk cpu.utilization, k8s.node.name=$n, 120 s: $p1 points in $s1 10 s slots, first point at +$first s (the read the paid lab makes around each reboot)"
  echo "rehearsal: Splunk host properties for $n: $(host_props "$n")"
fi
[ "$ok" = 1 ] && emit fixed || emit not_fixed

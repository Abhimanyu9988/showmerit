# Shared by reproduce.sh and fix.sh. Sourced, never run alone.
# The question: on Amazon Linux 2023 launched before the 18 Dec 2026 fix for Dirty Wrap (CVE-2026-145930), what does dnf
# install, and what puts the fixed kernel in the running kernel?
#   Standard AL2023 (EC2 from the AL2023 AMI): fresh containers from the official amazonlinux images, which use the same AL2023
#     repositories. img17 = amazonlinux:2023.12.20261217.0 (repository version before the fix), img19 =
#     amazonlinux:2023.12.20261219.0 (after it), two fresh containers each. dnf repoquery gives the newest kernel6.12 dnf
#     would install: with the image's own repository version (reproduce.sh), then with --releasever=latest (fix.sh).
#     fix.sh also runs --releasever 2023.12.20261218, the advisory's own command, in fresh img17 containers.
#   EKS AL2023 nodes: both nodes of the cluster, on the EKS 1.34 AL2023 AMI v20261216 (pinned: the newest entry in the EKS AMI CHANGELOG on
#     27 Dec 2026, built on AL2023 2023.12.20261215, before the fix), read on the host through a privileged pod
#     (k8s/10-host.yaml) with nsenter. Two things can block the fix there, the AMI's kernel versionlock and the node's repository
#     version, so each is changed alone, then both:
#       reproduce.sh: locked + own version (plain `dnf -y upgrade kernel6.12`), locked + 2023.12.20261218 (AWS's advisory
#                     command), unlocked (`dnf versionlock delete`) + own version (plain upgrade again).
#       fix.sh:       unlocked + 2023.12.20261218 (the advisory command), the lock put back at the installed builds, then one
#                     reboot per node, one node at a time (drained first), uname -r once it is back, and the Splunk OTel
#                     Collector agent's cpu.utilization points for the node in the 120 s before the reboot and after Ready.
# One change per step; every version is printed as dnf, rpm or uname print it, then compared with the fixed version by code.
export LC_ALL=C
. ./clock.sh   # start_clock, cap, fail, emit, why, why_agent: generic helpers
ADVISORY_REL=2023.12.20261218          # the --releasever in AWS's advisory command
CVE=CVE-2026-145930
image_of() { case "$1" in *img17-*) echo amazonlinux:2023.12.20261217.0 ;; *img19-*) echo amazonlinux:2023.12.20261219.0 ;; esac; }

# The fixed build of each AL2023 kernel package and its advisory (alas.aws.amazon.com, 18 Dec 2026). EKS 1.34 nodes run
# kernel6.12; the package is read from the node, never assumed.
fixed_of() { case "$1" in kernel) echo 6.1.193-244.422.amzn2023 ;; kernel6.12) echo 6.12.120-145.220.amzn2023 ;; kernel6.18) echo 6.18.65-135.195.amzn2023 ;; esac; }
advisory_of() { case "$1" in kernel) echo ALAS2023-2026-3658 ;; kernel6.12) echo ALAS2023-2026-3660 ;; kernel6.18) echo ALAS2023-2026-3661 ;; esac; }
is_fixed() {   # package, version-release (or uname -r): 1 if at or past the fixed build, 0 if older or empty
  local fixed v=${2%.x86_64}; v=${v%.aarch64}; fixed=$(fixed_of "$1")
  [ -n "$v" ] && [ -n "$fixed" ] || { echo 0; return; }
  [ "$(printf '%s\n%s\n' "$fixed" "$v" | sort -V | head -1)" = "$fixed" ] && echo 1 || echo 0
}
measure() { echo "HERO_MEASURE: $1[$2]=$3"; }

# ---------- standard AL2023: repository queries in fresh containers ----------
# A run is <image>-<n>; its pod and file are repo-<mode>-<run>. Modes: own (the image's own repository version, as a plain
# dnf upgrade uses it), latest (--releasever=latest), adv (--releasever 2023.12.20261218, the advisory's own command).
repo_runs() {   # mode, seconds allowed, runs...: one fresh pod per run, all at once; each prints REPO lines.
  # Returns 1 on a problem instead of failing, because it runs in the background beside the node steps.
  local mode=$1 t=$2 r bad=0; shift 2
  for r in "$@"; do
    kubectl -n demo delete pod "repo-$mode-$r" --ignore-not-found --wait=true >/dev/null 2>&1
    sed -e "s/RUN/$mode-$r/" -e "s|IMAGE|$(image_of "$r")|" -e "s/MODE/$mode/" k8s/20-repo.yaml | kubectl apply -f - >/dev/null || { echo "could not start the repo pod for $mode-$r"; return 1; }
  done
  for r in "$@"; do
    kubectl -n demo wait "pod/repo-$mode-$r" --for=jsonpath='{.status.phase}'=Succeeded --timeout="${t}s" >/dev/null || { echo "the repo pod for $mode-$r did not finish"; kubectl -n demo logs "repo-$mode-$r" --tail=5 2>&1 | cut -c1-200; bad=1; }
    kubectl -n demo logs "repo-$mode-$r" > "repo-$mode-$r.txt" 2>&1
  done
  return "$bad"
}
repo_field() { sed -n "s/^REPO $2=//p" "repo-$1.txt" | head -1; }   # file stem (<mode>-<run>), field

# ---------- EKS AL2023 nodes: the host, through the privileged pod ----------
host_pod() { kubectl -n demo get pod -l app=host --field-selector "spec.nodeName=$1" -o jsonpath='{.items[0].metadata.name}' 2>/dev/null; }
hx() {   # node, seconds, command...: run a command on the node's host (all namespaces of PID 1)
  local node=$1 t=$2 pod; shift 2
  pod=$(host_pod "$node"); [ -n "$pod" ] || { echo "no host pod on $node"; return 1; }
  timeout "$t" kubectl -n demo exec "$pod" -- nsenter -t 1 -m -u -i -n -p -- "$@"
}
newest_installed() { hx "$1" 30 rpm -q --qf '%{VERSION}-%{RELEASE}\n' "$2" 2>/dev/null | grep -E '^[0-9]' | sort -V | tail -1; }
al2023_nodes() {   # 1 if every node runs Amazon Linux 2023 (the paid lab), 0 otherwise (the free rehearsal's kind nodes).
  # grep -q, not grep -c: under pipefail a count of 0 exits 1 and would turn a 1 into a 0 (paid run 52114017029 skipped its nodes).
  local list
  list=$(kubectl get nodes -o jsonpath='{range .items[*]}{.status.nodeInfo.osImage}{"\n"}{end}')
  [ -n "$list" ] && ! grep -qv '^Amazon Linux 2023' <<<"$list" && echo 1 || echo 0
}
host_ready() {   # seconds allowed: the host pod Ready on every node
  kubectl -n demo rollout status daemonset/host --timeout="$(cap "$1" 300)s" >/dev/null || { why; fail "the host pods are not ready"; }
}
host_restarts() {   # how often a host pod's container was restarted, and why: a killed container loses the node step it was running
  kubectl -n demo get pod -l app=host -o jsonpath='{range .items[*]}{.spec.nodeName}{" restarts="}{.status.containerStatuses[0].restartCount}{" last="}{.status.containerStatuses[0].lastState.terminated.reason}{"\n"}{end}'
}
boot_id() { kubectl get node "$1" -o jsonpath='{.status.nodeInfo.bootID}'; }
node_ready() { kubectl get node "$1" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}'; }
# The nodes' AMI: main.tf reads the release's own SSM parameter, so every node starts on v20261216:
#   data "aws_ssm_parameter" "ami" { name = "/aws/service/eks/optimized-ami/1.34/amazon-linux-2023/x86_64/standard/amazon-eks-node-al2023-x86_64-standard-1.34-v20261216/image_id" }
# reproduce.sh checks every node's AMI name for it before any other step.
AMI_RELEASE=v20261216
rec_al2023_version() {   # "ami-id name date" of the recommended AMI: prints its release, the AL2023 version that release is
  # built on (its kernel 6.12 x86_64 source AMI in the EKS AMI CHANGELOG), and recommended_ami_kernel_fixed
  local rel base bv i
  rel=$(grep -o -- '-v[0-9]\{8\}' <<<"$1" | head -1); rel=${rel#-}
  [ -n "$rel" ] || { echo "recommended AMI: no release tag in '$1'"; measure recommended_ami_kernel_fixed recommended null; return 0; }
  for i in 1 2 3; do
    curl -sS --max-time 30 https://raw.githubusercontent.com/awslabs/amazon-eks-ami/main/CHANGELOG.md -o changelog.md 2>/dev/null && [ -s changelog.md ] && break
    sleep 5
  done
  base=$(awk -v r="# AMI Release $rel" '$0 == r {f = 1; next} f && /^# AMI Release/ {exit} f' changelog.md 2>/dev/null |
    grep -o 'al2023-ami-minimal-2023\.[0-9]*\.[0-9]*\.[0-9]*-kernel-6\.12-x86_64' | head -1)
  bv=$(sed -n 's/^al2023-ami-minimal-\(2023\.[0-9]*\.[0-9]*\)\..*/\1/p' <<<"$base")
  echo "recommended AMI release $rel; EKS AMI CHANGELOG, # AMI Release $rel, kernel 6.12 x86_64 source AMI: ${base:-section not found}"
  if [ -n "$bv" ]; then
    measure recommended_ami_kernel_fixed recommended "$( [ "$(printf '%s\n%s\n' "$ADVISORY_REL" "$bv" | sort -V | head -1)" = "$ADVISORY_REL" ] && echo 1 || echo 0)"
  else
    measure recommended_ami_kernel_fixed recommended null
  fi
}
ami_name() {   # AMI id: id, name and creation date (empty in the free rehearsal, where aws is a stand-in)
  [ -n "$1" ] && [ "$1" != None ] && aws ec2 describe-images --image-ids "$1" --query 'Images[0].[ImageId,Name,CreationDate]' --output text 2>/dev/null
}
ami_of() {   # node: the AMI the instance was launched from, by name
  local id img
  id=$(kubectl get node "$1" -o jsonpath='{.spec.providerID}'); id=${id##*/}
  [ -n "$id" ] || return 0
  img=$(aws ec2 describe-instances --instance-ids "$id" --query 'Reservations[0].Instances[0].ImageId' --output text 2>/dev/null)
  ami_name "$img"
}

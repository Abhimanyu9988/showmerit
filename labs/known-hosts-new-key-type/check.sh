#!/usr/bin/env bash
# One line of the new host key type (ssh-mldsa44-ed25519) in known_hosts: which tools then refuse the whole file?
# No account and no login anywhere but on our own throwaway servers. gitlab.com, github.com and hf.co: host keys are read, nothing else.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
K=$(mktemp -d); chmod 755 "$K"; LOG=$OUT/log.txt; : > "$LOG"; R=$OUT/tools.tsv; D=$OUT/digests.tsv; : > "$D"
NEW=alpine:3.25
ARGO="v3.5.13 v3.6.7 v3.7.0-rc1"; FLUX=2.10.2; RCLONE=1.76.1; PODMAN=v6.2.1; KOPIA=0.23.1
clean() { tr '\n\t\r' '   ' | sed -E 's/  +/ /g; s/([0-9]{1,3}\.){3}[0-9]{1,3}/IP/g; s/^ //; s/ $//' | cut -c1-420; }
dig() { printf '%s\t%s\n' "$1" "$(docker image inspect "$1" --format '{{if .RepoDigests}}{{index .RepoDigests 0}}{{end}}')" >> "$D"; }
types() { awk '!/^#/ && NF>2 {print $2}' "$1" | sort | uniq -c | awk '{printf "%s%s x%s", (NR>1?", ":""), $2, $1} END{if(!NR)printf "(empty)"}'; }

kind create cluster --name kh --wait 120s >> "$LOG" 2>&1 || { echo "no cluster" >> "$LOG"; exit 1; }
kind version > "$OUT/versions.txt"; kubectl version 2>/dev/null | grep Server >> "$OUT/versions.txt"

# 1. three small ssh servers. git1 and git2 have an ed25519 host key only. "newhost" has both types, like gitlab.com.
docker pull -q $NEW >/dev/null; dig $NEW
docker run --rm -v "$K:/k" $NEW sh -c 'apk add -q openssh; ssh -V; ssh-keygen -q -t ed25519 -N "" -C lab -f /k/ctl; chmod 644 /k/ctl*
  ssh-keygen -A >/dev/null; echo "host keys that ssh-keygen -A makes: $(cat /etc/ssh/*.pub | cut -d" " -f1 | sort | tr "\n" " ")"' >> "$OUT/versions.txt" 2>&1
server() { # name, extra host key?
  docker run -d --name "$1" --hostname "$1" --network kind --network-alias "$1.lab" -v "$K:/k" $NEW sleep infinity >/dev/null
  docker exec -e PQ="$2" "$1" sh -c 'apk add -q openssh git && adduser -D -s /bin/sh git && echo "git:$(head -c 30 /dev/urandom | base64)" | chpasswd 2>/dev/null
    mkdir -p /home/git/.ssh /run/sshd; cp /k/ctl.pub /home/git/.ssh/authorized_keys; chown -R git /home/git; chmod 700 /home/git/.ssh; chmod 600 /home/git/.ssh/authorized_keys
    rm -f /etc/ssh/ssh_host_*; ssh-keygen -q -t ed25519 -N "" -f /etc/ssh/ssh_host_ed25519_key; printf "HostKey /etc/ssh/ssh_host_ed25519_key\n" > /tmp/h
    if [ "$PQ" = 1 ]; then ssh-keygen -q -t mldsa44-ed25519 -N "" -f /etc/ssh/ssh_host_mldsa44_ed25519_key; echo "HostKey /etc/ssh/ssh_host_mldsa44_ed25519_key" >> /tmp/h; fi
    cat /tmp/h /etc/ssh/sshd_config > /tmp/c; cp /tmp/c /etc/ssh/sshd_config; /usr/sbin/sshd
    su git -c "cd ~; git init -q -b main work; cd work; git config user.email lab@example.com; git config user.name lab
      printf \"apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: from-$(hostname)\ndata:\n  value: one\n\" > cm.yaml; git add .; git commit -qm one; git clone -q --bare . ~/repo.git; git remote add o ~/repo.git"' >> "$LOG" 2>&1
}
server git1 0; server git2 0; server newhost 1
push() { docker exec git1 su git -c "cd ~/work; sed -i 's/value: .*/value: $1/' cm.yaml; git commit -qam $1; git push -q o main" >> "$LOG" 2>&1; }
scan() { docker run --rm --network kind $NEW sh -c "apk add -q openssh-client; ssh-keyscan $* 2>/dev/null" | grep -v '^#'; }
scan git1.lab git2.lab | sort > "$K/A"
scan newhost.lab | sort > "$K/new-all"; scan -t ed25519 newhost.lab > "$K/new-ed"
scan gitlab.com | sort > "$K/gitlab-scan"; echo "ssh-keyscan gitlab.com: $(types "$K/gitlab-scan")" >> "$OUT/versions.txt"
cat "$K/A" "$K/new-all" > "$K/B"; cat "$K/A" "$K/new-ed" > "$K/C"; chmod 644 "$K"/*
{ for f in A B C; do echo "$f: $(types "$K/$f")"; done; } > "$OUT/files.txt"; cat "$OUT/files.txt"
grep -q 'ssh-mldsa44-ed25519' "$K/B" || { echo "no new line in B: run doesn't count" | tee -a "$OUT/files.txt"; }

# 2. does the line get into the file by itself? ~/.ssh/known_hosts, default settings, OpenSSH 10.6
cat > "$K/auto.sh" <<'S'
apk add -q openssh-client; mkdir -p ~/.ssh; chmod 700 ~/.ssh; cp /k/ctl /tmp/ctl; chmod 600 /tmp/ctl
t() { awk '!/^#/ && NF>2 {print $2}' ~/.ssh/known_hosts 2>/dev/null | sort | tr '\n' ' '; }
go() { rm -f ~/.ssh/known_hosts*; [ -n "$2" ] && ssh-keyscan -t ed25519 "$1" 2>/dev/null | grep -v '^#' > ~/.ssh/known_hosts; b=$(t)
  x=$(ssh -i /tmp/ctl -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=accept-new "git@$1" echo logged-in 2>/dev/null); sleep 2
  printf '%s\t%s\t%s\t%s\n' "$1" "${b:-(no file)}" "${x:-no login}" "$(t)"; }
printf 'server\tkey types in known_hosts before\tlogin\tafter one connection\n'
go newhost.lab ""; go newhost.lab old; go gitlab.com ""; go gitlab.com old
printf '\nssh-keyscan with no options\n'; for h in gitlab.com hf.co github.com newhost.lab; do [ $h = hf.co ] && ssh-keyscan -T 15 hf.co 2>&1 | grep -v AAAA | head -4 >&2; printf '%s\t%s\n' $h "$(ssh-keyscan -T 15 $h 2>/dev/null | grep -v '^#' | cut -d' ' -f2 | sort | tr '\n' ' ')"; done
S
docker run --rm --network kind -v "$K:/k:ro" $NEW sh /k/auto.sh > "$OUT/how-it-gets-in.tsv" 2>>"$LOG"

# 3. tools. A = old lines only, B = A plus what ssh-keyscan prints for the new host, C = A plus its ed25519 line only. Target is always git1 (old key).
printf 'tool\tA: old lines only\tB: one new line for another server\tC: that server with its ed25519 line only\n' > "$R"
row() { # label, function that takes a known_hosts file
  local l=$1 f=$2 a b c; a=$($f A 2>&1 | clean); b=$($f B 2>&1 | clean); c=$($f C 2>&1 | clean); printf '%s\t%s\t%s\t%s\n' "$l" "$a" "$b" "$c" | tee -a "$R"; }
ossh() { docker run --rm --network kind -v "$K:/k:ro" "$IMG" sh -c "$PRE; cp /k/ctl /tmp/ctl; chmod 600 /tmp/ctl; ssh -V 2>&1 | cut -d, -f1; ssh -F /dev/null -i /tmp/ctl -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile=/k/$1 git@git1.lab echo WORKS"; }
IMG=$NEW PRE='apk add -q openssh-client'; row "ssh, Alpine 3.25" ossh
DEB='(apt-get update -q; apt-get install -yq --no-install-recommends openssh-client) >/dev/null 2>&1'
IMG=debian:13 PRE=$DEB; docker pull -q $IMG >/dev/null; dig $IMG; row "ssh, Debian 13" ossh
IMG=ubuntu:24.04 PRE=$DEB; docker pull -q $IMG >/dev/null; dig $IMG; row "ssh, Ubuntu 24.04" ossh
docker pull -q rclone/rclone:$RCLONE >/dev/null 2>>"$LOG"; dig rclone/rclone:$RCLONE
rcl() { docker run --rm --network kind -v "$K:/k:ro" rclone/rclone:$RCLONE lsd :sftp: --sftp-host git1.lab --sftp-user git --sftp-key-file /k/ctl --sftp-known-hosts-file /k/$1 --retries 1 --low-level-retries 1 2>&1 | sed -E 's/^[0-9/]+ [0-9:]+ //; s/^ +-?[0-9]+ [0-9-]+ [0-9:]+ +-?[0-9]+ /WORKS, lists /' ; }
row "rclone $RCLONE (sftp, known_hosts_file set)" rcl
docker pull -q kopia/kopia:$KOPIA >/dev/null 2>>"$LOG"; dig kopia/kopia:$KOPIA
kop() { docker exec git1 sh -c 'rm -rf /home/git/kopia; mkdir /home/git/kopia; chown git /home/git/kopia'; docker run --rm --network kind -v "$K:/k:ro" -e KOPIA_PASSWORD=lab kopia/kopia:$KOPIA repository create sftp --path=/home/git/kopia --host=git1.lab --username=git --keyfile=/k/ctl --known-hosts=/k/$1 2>&1 | grep -iE 'error|refus|unknown|unable|connected to repo|knownhosts' | head -2; }
row "Kopia $KOPIA (sftp)" kop
PI=quay.io/podman/stable:$PODMAN; docker pull -q $PI >/dev/null 2>>"$LOG"; dig $PI
docker run -d --name pod1 --hostname pod1 --network kind --network-alias pod1.lab --privileged -v "$K:/k:ro" --entrypoint sleep $PI infinity >/dev/null
docker exec pod1 sh -c 'dnf install -yq openssh-server; ssh-keygen -q -t ed25519 -N "" -f /etc/ssh/ssh_host_ed25519_key; mkdir -p /root/.ssh /run/podman; cp /k/ctl.pub /root/.ssh/authorized_keys; chmod 700 /root/.ssh; chmod 600 /root/.ssh/authorized_keys
  printf "HostKey /etc/ssh/ssh_host_ed25519_key\nPermitRootLogin yes\n" > /tmp/c; cat /etc/ssh/sshd_config >> /tmp/c; /usr/sbin/sshd -f /tmp/c; nohup podman system service -t 0 unix:///run/podman/podman.sock >/tmp/svc 2>&1 &' >> "$LOG" 2>&1; sleep 5
scan -t ed25519 pod1.lab > "$K/pod"
podm() { docker run --rm --network kind --privileged -v "$K:/k:ro" --entrypoint sh $PI -c "mkdir -p /root/.ssh; cat /k/pod /k/$1 > /root/.ssh/known_hosts; cp /k/ctl /root/ctl; chmod 600 /root/ctl; podman --remote --url ssh://root@pod1.lab:22/run/podman/podman.sock --identity /root/ctl info --format 'WORKS, server {{.Version.Version}}'" 2>&1 | grep -E 'WORKS|^Error'; }
row "Podman $PODMAN (remote)" podm
docker rm -f pod1 >/dev/null 2>&1

# 4. Flux
curl -fsSL "https://github.com/fluxcd/flux2/releases/download/v$FLUX/flux_${FLUX}_linux_amd64.tar.gz" | tar xz -C /tmp flux
/tmp/flux install --components=source-controller >> "$LOG" 2>&1
echo "Flux $FLUX: $(kubectl -n flux-system get deploy source-controller -o jsonpath='{.spec.template.spec.containers[0].image}')" >> "$OUT/versions.txt"
flx() { kubectl -n flux-system create secret generic lab --from-file=identity="$K/ctl" --from-file=identity.pub="$K/ctl.pub" --from-file=known_hosts="$K/$1" --dry-run=client -o yaml | kubectl apply -f - >> "$LOG"
  kubectl -n flux-system delete gitrepository lab --ignore-not-found >> "$LOG"
  printf 'apiVersion: source.toolkit.fluxcd.io/v1\nkind: GitRepository\nmetadata: {name: lab, namespace: flux-system}\nspec: {interval: 1m, url: "ssh://git@git1.lab/home/git/repo.git", ref: {branch: main}, secretRef: {name: lab}}\n' | kubectl apply -f - >> "$LOG"
  for i in $(seq 30); do sleep 2; m=$(kubectl -n flux-system get gitrepository lab -o jsonpath='Ready={.status.conditions[?(@.type=="Ready")].status} {.status.conditions[?(@.type=="Ready")].reason}: {.status.conditions[?(@.type=="Ready")].message}'); case $m in "Ready=True"*|"Ready=False"*) break;; esac; done
  echo "$m" | sed -E 's/sha1:[0-9a-f]+/sha1:(id)/'; }
row "Flux $FLUX (GitRepository over SSH)" flx
{ echo "# flux create secret git --url=ssh://git@gitlab.com/... : key types it puts in known_hosts"; /tmp/flux create secret git x --url=ssh://git@gitlab.com/a/b --export 2>&1 | sed -E '/PRIVATE KEY/,/END/d' | grep -iE 'known_hosts|gitlab.com|error|✗' | sed -E 's/(AAAA.{20})[^ ]*/\1.../g' | cut -c1-300; } > "$OUT/flux-secret.txt"

# 5. Argo CD. Three apps: git1 and git2 over SSH with old keys, one public repository over HTTPS. Only the known_hosts ConfigMap changes.
AR=$OUT/argocd.tsv; printf 'Argo CD\tstep\tapp on git1 (SSH)\tapp on git2 (SSH)\tapp on github.com (HTTPS)\n' > "$AR"
n() { kubectl -n argocd "$@"; }
cmdata() { n get cm argocd-ssh-known-hosts-cm -o jsonpath='{.data.ssh_known_hosts}'; }
waitkh() { # until the running repo-server sees the ConfigMap, without a restart
  local p h w; p=$(n get pod -l app.kubernetes.io/name=argocd-repo-server -o name | head -1); w=$(cmdata)
  for i in $(seq 40); do n annotate --overwrite $p lab=$i >/dev/null 2>&1; sleep 3; h=$(n exec $p -c argocd-repo-server -- cat /app/config/ssh/ssh_known_hosts 2>/dev/null); [ "$h" = "$w" ] && return 0; done
  echo "known_hosts never reached repo-server" | tee -a "$AR"; }
kh() { n patch cm argocd-ssh-known-hosts-cm --type merge -p "$(jq -Rs '{data:{ssh_known_hosts:.}}' < "$1")" >> "$LOG"; waitkh; }
st() { n get app $1 -o json | jq -r '"\(.status.sync.status // "none")" + ((.status.conditions // []) | map(select(.type|test("Error"))) | map(" \(.type): \(.message)") | join(" "))' | clean; }
refresh() { # hard|normal
  for a in app1 app2 web; do n annotate --overwrite app $a argocd.argoproj.io/refresh=$1 >/dev/null; done
  for a in app1 app2 web; do for i in $(seq 45); do [ -z "$(n get app $a -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/refresh}')" ] && break; sleep 2; done; done; sleep 3; }
rec() { printf '%s\t%s\t%s\t%s\t%s\n' "$V" "$1" "$(st app1)" "$(st app2)" "$(st web)" | tee -a "$AR"; }
val() { echo "$V $1: $(kubectl -n default get cm from-git1 -o jsonpath='{.data.value}')" >> "$OUT/argocd-deploys.txt"; }
for V in $ARGO; do docker pull -q quay.io/argoproj/argocd:$V >/dev/null 2>>"$LOG"; dig quay.io/argoproj/argocd:$V
  push one-$V; kubectl create ns argocd >> "$LOG" 2>&1; kubectl -n default delete cm from-git1 from-git2 --ignore-not-found >> "$LOG" 2>&1
  curl -fsSL "https://raw.githubusercontent.com/argoproj/argo-cd/$V/manifests/install.yaml" -o /tmp/argo.yaml
  n apply --server-side --force-conflicts -f /tmp/argo.yaml >> "$LOG" 2>&1
  cmdata > "$K/def"; echo "$V as shipped: $(types "$K/def"); gitlab.com: $(awk '$1 ~ /gitlab.com/ {print $2}' "$K/def" | sort | tr '\n' ' ')" >> "$OUT/argocd-shipped-file.txt"
  for d in argocd-repo-server argocd-server argocd-redis; do n rollout status deploy/$d --timeout=240s >> "$LOG" 2>&1; done; n rollout status sts/argocd-application-controller --timeout=240s >> "$LOG" 2>&1
  for g in git1 git2; do n create secret generic repo-$g --from-literal=type=git --from-literal=url=ssh://git@$g.lab/home/git/repo.git --from-file=sshPrivateKey="$K/ctl" >> "$LOG"; n label secret repo-$g argocd.argoproj.io/secret-type=repository >> "$LOG"; done
  for x in A B C; do { cat "$K/def"; echo; cat "$K/$x"; } | grep -v '^$' > "$K/argo-$x"; done
  kh "$K/argo-A"
  app() { printf 'apiVersion: argoproj.io/v1alpha1\nkind: Application\nmetadata: {name: %s, namespace: argocd}\nspec:\n  project: default\n  source: {repoURL: "%s", path: "%s", targetRevision: HEAD}\n  destination: {server: https://kubernetes.default.svc, namespace: default}\n  syncPolicy: {automated: {}}\n' "$1" "$2" "$3" | kubectl apply -f - >> "$LOG"; }
  app app1 ssh://git@git1.lab/home/git/repo.git .; app app2 ssh://git@git2.lab/home/git/repo.git .; app web https://github.com/argoproj/argocd-example-apps.git guestbook
  sleep 15; refresh hard; sleep 8; refresh hard; rec "1. old lines only"; val "value in the cluster after step 1"
  # the way Argo CD's own docs add a host: ssh-keyscan piped into argocd cert add-ssh
  kind get kubeconfig --name kh --internal > "$K/kc"; kubectl --kubeconfig "$K/kc" config set-context --current --namespace argocd >/dev/null; chmod 644 "$K/kc"
  { echo "## $V: ssh-keyscan newhost.lab | argocd cert add-ssh --batch"; docker run --rm -i --network kind -v "$K:/k:ro" -e KUBECONFIG=/k/kc --entrypoint argocd quay.io/argoproj/argocd:$V --core cert add-ssh --batch < "$K/new-all" 2>&1 | sed -E "s/time=\"?[^ ]+ ?//" | clean; echo
    cmdata > "$K/after"; echo "lines for newhost.lab in the ConfigMap now: $(awk '$1 ~ /newhost/ {print $2}' "$K/after" | sort | tr '\n' ' ')"; } >> "$OUT/argocd-cli.txt"
  waitkh; refresh hard; rec "2. after argocd cert add-ssh"
  kh "$K/argo-B"; refresh hard; rec "3. new line written with kubectl, hard refresh"
  push two-$V; refresh normal; sleep 10; rec "4. new commit pushed to git1, normal refresh"; val "value after a new commit (two-$V expected if deploys work)"
  { grep -v gitlab.com "$K/argo-A"; cat "$K/gitlab-scan"; } > "$K/argo-G"; kh "$K/argo-A"; refresh hard; kh "$K/argo-G"; refresh hard; rec "4b. only GitLab's own lines renewed with: ssh-keyscan gitlab.com"
  kh "$K/argo-C"; refresh hard; sleep 8; refresh normal; sleep 5; rec "5. way out: that host with its ed25519 line only"; val "value after the way out"
  echo "Argo CD $V: $(n get deploy argocd-repo-server -o jsonpath='{.spec.template.spec.containers[0].image}')" >> "$OUT/versions.txt"
  n logs deploy/argocd-repo-server --tail=2000 2>/dev/null | grep -m1 'unknown key algorithm' | cut -c1-700 >> "$LOG"
  n delete app --all >> "$LOG" 2>&1; kubectl delete ns argocd >> "$LOG" 2>&1
  date -u +"$V done %T" >> "$OUT/when.txt"
done
{ helm repo add argo https://argoproj.github.io/argo-helm >/dev/null; helm show chart argo/argo-cd | grep -E '^(version|appVersion)'; helm show values argo/argo-cd > /tmp/v.yaml; echo "new key type in its values: $(grep -c mldsa44 /tmp/v.yaml) lines"; } > "$OUT/argocd-helm-chart.txt" 2>&1
docker rm -f git1 git2 newhost >/dev/null 2>&1; kind delete cluster --name kh >/dev/null 2>&1; rm -rf "$K" 2>/dev/null || sudo rm -rf "$K"
cd "$OUT"; sha256sum files.txt how-it-gets-in.tsv tools.tsv flux-secret.txt argocd.tsv argocd-cli.txt argocd-deploys.txt argocd-shipped-file.txt > hashes.txt; date -u +"end %F %T UTC" >> when.txt; cat hashes.txt
[ "$(wc -l < argocd.tsv)" -ge 16 ]

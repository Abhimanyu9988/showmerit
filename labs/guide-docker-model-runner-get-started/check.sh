#!/usr/bin/env bash
# Follows Docker's "Get started with DMR" (https://docs.docker.com/ai/model-runner/get-started/), the Docker Engine
# route and the "From the Docker CLI" tabs, word for word, on a plain GitHub runner (Ubuntu, no GPU).
# Source read: guide-as-read/get-started.md (blob 6adc84f on docker/docs main 4649f6e, 21 Dec 2026; read 23 Dec 2026).
# Anything marked [ours] is not in the guide. Not run: Docker Desktop tabs, the RPM tab, `docker model push`
# and `docker model package --push` (both need a Docker Hub account), the 4.4 GB Mistral download for package.
# No cloud account, no secrets, no sign-up.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
G=guide-as-read/get-started.md
for c in 'sudo apt-get install docker-model-plugin' 'docker model version' 'docker model run ai/smollm2' \
  'docker model uninstall-runner --images && docker model install-runner' 'docker model pull ai/smollm2:360M-Q4_K_M' \
  'docker model pull hf.co/bartowski/Llama-3.2-1B-Instruct-GGUF' 'docker model tag ai/smollm2 myorg/smollm2' \
  'TCP support is enabled by default for Docker Engine on port `12434`'; do
  grep -qF -- "$c" "$G" || { echo "LAB INCOMPLETE: the page no longer has: $c"; exit 1; }; done

note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
clean() { sed -E 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b[()][A-Z0-9]//g; s/\x1b\][^\a]*\a//g; s/\r/\n/g' | grep -av '^[[:space:]]*$'; }
now() { date +%s; }
one() { tr '\n' ' ' | tr -s ' ' | cut -c1-${1:-300}; }

echo "## the machine"; uname -a; . /etc/os-release; echo "$PRETTY_NAME"; nproc; free -g | head -2; df -h / | tail -1
{ echo "os: $PRETTY_NAME"; echo "arch: $(uname -m)"; echo "cpus: $(nproc)"; echo "memory: $(free -g | awk '/Mem/{print $2}') GB";
  echo "docker: $(docker version --format '{{.Server.Version}}' 2>&1)"; echo "docker package: $(dpkg-query -W -f='${Package} ${Version}\n' docker-ce moby-engine docker.io 2>/dev/null | tr '\n' ' ')"; } > "$OUT/versions.txt"
echo "## apt sources that mention docker (before)"; grep -rls 'download.docker.com' /etc/apt/sources.list /etc/apt/sources.list.d/ 2>&1; ls /etc/apt/sources.list.d/

echo; echo "######## step 1: install the package (Ubuntu/Debian tab)"
echo '$ sudo apt-get update'; T=$(now); sudo apt-get update 2>&1 | tail -15; RC1=${PIPESTATUS[0]}
echo '$ sudo apt-get install docker-model-plugin   [ours: -y, so it does not stop to ask]'
sudo apt-get install -y docker-model-plugin > /tmp/apt1.txt 2>&1; RC=$?; tail -20 /tmp/apt1.txt
FIRST="update exit $RC1, install exit $RC in $(( $(now)-T )) s: $(grep -aE 'Unable to locate|Setting up docker-model|newest version|E:' /tmp/apt1.txt | one 250)"
if [ $RC -ne 0 ]; then
  echo "[ours] the package isn't in this machine's apt sources. The guide's step before it says: Ensure you have installed"
  echo "[ours] Docker Engine (/engine/install/). That page's first step adds Docker's apt repository; we add only that, then retry."
  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc && sudo chmod a+r /etc/apt/keyrings/docker.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}") stable" | sudo tee /etc/apt/sources.list.d/docker-ours.list
  sudo apt-get update 2>&1 | tail -5; sudo apt-get install -y docker-model-plugin > /tmp/apt2.txt 2>&1; RC=$?; tail -20 /tmp/apt2.txt
  FIRST="$FIRST | [ours] after adding Docker's apt repository: exit $RC: $(grep -aE 'Setting up docker-model|Unable to locate|E:' /tmp/apt2.txt | one 200)"
fi
echo "docker-model-plugin: $(dpkg-query -W -f='${Version}' docker-model-plugin 2>&1)" >> "$OUT/versions.txt"
note 1 'sudo apt-get update; sudo apt-get install docker-model-plugin' $RC 'Docker Model Runner is available as a package. To install it, run ...' "$FIRST"

echo; echo "######## step 2: Test the installation: docker model version"
timeout 120 docker model version > /tmp/v.txt 2>&1; RC=$?; cat /tmp/v.txt; echo "docker model version: $(one 200 < /tmp/v.txt)" >> "$OUT/versions.txt"
note 2 'docker model version' $RC 'prints the version (test the installation)' "exit $RC: $(one 250 < /tmp/v.txt)"

echo; echo "######## step 3: Test the installation: docker model run ai/smollm2 (interactive)"
docker ps -a --format '{{.Names}} {{.Image}} {{.Status}}' > /tmp/before-ps.txt
rm -f /tmp/k1; mkfifo /tmp/k1; exec 7<>/tmp/k1; : > /tmp/o1; T=$(now)
script -qfec 'docker model run ai/smollm2' /tmp/o1 <&7 >/dev/null & RUN=$!
# [ours] wait until the chat says how to leave, or the command ends
for i in $(seq 1 600); do clean < /tmp/o1 2>/dev/null | grep -aqiE "/bye|^> " && break; kill -0 $RUN 2>/dev/null || break; sleep 1; done
READY=$(( $(now)-T )); echo "[ours] chat ready (or command ended) after ${READY} s"; clean < /tmp/o1 | tail -15
if kill -0 $RUN 2>/dev/null; then
  printf 'Say hello in one sentence.\r' >&7; T2=$(now)                       # [ours] our question
  L=0; Q=0; for i in $(seq 1 300); do n=$(wc -c < /tmp/o1); if [ "$n" = "$L" ]; then Q=$((Q+1)); else Q=0; L=$n; fi
    [ $Q -ge 8 ] && [ $(( $(now)-T2 )) -gt 10 ] && break; kill -0 $RUN 2>/dev/null || break; sleep 1; done
  GOT=$(( $(now)-T2 )); echo "[ours] output quiet after ${GOT} s; typing /bye"; printf '/bye\r' >&7
  for i in $(seq 1 30); do kill -0 $RUN 2>/dev/null || break; sleep 1; done
  if kill -0 $RUN 2>/dev/null; then echo '[ours] still running 30 s after /bye, stopping it'; kill $RUN; fi
fi
wait $RUN 2>/dev/null; RC=$?; exec 7>&-
clean < /tmp/o1 | grep -av '^Script \(started\|done\)' > "$OUT/model-run-interactive.txt"; tail -30 "$OUT/model-run-interactive.txt"
ANS=$(awk '/Say hello in one sentence/{f=1;next} f' "$OUT/model-run-interactive.txt" | grep -av '/bye' | awk '!s[$0]++' | one 300)
docker ps -a --format '{{.Names}} {{.Image}} {{.Status}}' | tee "$OUT/containers-after-run.txt"
echo "runner containers: $(grep -i model "$OUT/containers-after-run.txt" | one 200)" >> "$OUT/versions.txt"
note 3 'docker model run ai/smollm2' $RC 'Test the installation (a chat with the model starts)' "chat ready after ${READY} s; answer: '$ANS'; exit $RC after /bye; first lines: $(head -6 "$OUT/model-run-interactive.txt" | one 250)"
timeout 60 docker model status 2>&1 | tee "$OUT/model-status.txt"
timeout 60 docker model ls 2>&1 | tee "$OUT/model-ls-1.txt"

echo; echo "######## step 4: Note: TCP support is enabled by default for Docker Engine on port 12434"
R1=$(curl -s -m 10 -o /tmp/t1 -w '%{http_code}' http://localhost:12434/ 2>&1); B1=$(head -c 200 /tmp/t1 2>/dev/null)
R2=$(curl -s -m 10 -o "$OUT/tcp-models.json" -w '%{http_code}' http://localhost:12434/engines/v1/models 2>&1)   # [ours] path from the API reference page
echo "GET / -> $R1 $B1"; echo "GET /engines/v1/models -> $R2"; head -c 600 "$OUT/tcp-models.json"; echo
ss -ltnp 2>/dev/null | grep -a 12434
note 4 'curl http://localhost:12434/ [ours]' 0 'TCP support is enabled by default for Docker Engine on port 12434' "GET / -> HTTP $R1 '$(echo $B1 | one 80)'; GET /engines/v1/models -> HTTP $R2: $(head -c 200 "$OUT/tcp-models.json" | one 200)"

echo; echo "######## step 5: Update DMR in Docker Engine"
BEFORE=$(docker model ls 2>&1 | one 300); IMGB=$(docker images --format '{{.Repository}}:{{.Tag}}' | grep -i model | one 200)
echo '$ docker model uninstall-runner --images && docker model install-runner'; T=$(now)
timeout 600 bash -c 'docker model uninstall-runner --images && docker model install-runner' 2>&1 | tail -20; RC=${PIPESTATUS[0]}
sleep 5   # [ours]
AFTER=$(timeout 120 docker model ls 2>&1 | one 300); IMGA=$(docker images --format '{{.Repository}}:{{.Tag}}' | grep -i model | one 200)
echo "models before: $BEFORE"; echo "models after: $AFTER"; echo "runner images before: $IMGB"; echo "runner images after: $IMGA"
note 5 'docker model uninstall-runner --images && docker model install-runner' $RC 'local models are preserved and only the Docker Model Runner images are removed' "exit $RC in $(( $(now)-T )) s; models before: $BEFORE | after: $AFTER | runner images before: $IMGB | after: $IMGA"

echo; echo "######## step 6: Pull a model (From the Docker CLI)"
for m in ai/smollm2:360M-Q4_K_M hf.co/bartowski/Llama-3.2-1B-Instruct-GGUF; do
  echo "\$ docker model pull $m"; T=$(now); timeout 900 docker model pull "$m" > /tmp/pull.txt 2>&1; RC=$?
  clean < /tmp/pull.txt | awk '!s[$0]++' | tail -8
  note 6 "docker model pull $m" $RC 'the model is pulled and cached locally' "exit $RC in $(( $(now)-T )) s: $(clean < /tmp/pull.txt | tail -3 | one 200)"
done
timeout 60 docker model ls 2>&1 | tee "$OUT/model-ls-2.txt"

echo; echo "######## step 7: Run a model (From the Docker CLI: use docker model run)"
for m in ai/smollm2:360M-Q4_K_M hf.co/bartowski/Llama-3.2-1B-Instruct-GGUF; do
  f="$OUT/run-$(echo "$m" | tr '/:' '__').txt"
  echo "\$ docker model run $m \"Say hello in one sentence.\"   [ours: the prompt]"; T=$(now)
  timeout 400 docker model run "$m" "Say hello in one sentence." > "$f" 2>&1; RC=$?; cat "$f"
  note 7 "docker model run $m \"Say hello in one sentence.\"" $RC 'the model runs and answers' "exit $RC in $(( $(now)-T )) s: $(one 250 < "$f")"
done

echo; echo "######## step 8: Publish a model, first command only (tag); push and package need a Docker Hub account"
timeout 120 docker model tag ai/smollm2 myorg/smollm2 > /tmp/tag.txt 2>&1; RC=$?; cat /tmp/tag.txt
LS=$(timeout 60 docker model ls 2>&1 | tee "$OUT/model-ls-3.txt" | grep -ai 'myorg' | one 200)
note 8 'docker model tag ai/smollm2 myorg/smollm2' $RC 'Tag a pulled model under a new name' "exit $RC: $(one 150 < /tmp/tag.txt); in docker model ls: '${LS:-not listed}'"

echo; echo "######## step 9: Troubleshooting: docker model logs"
timeout 60 docker model logs > "$OUT/model-logs.txt" 2>&1; RC=$?; tail -20 "$OUT/model-logs.txt"
note 9 'docker model logs' $RC 'displays the logs' "exit $RC (124 = still following after 60 s), $(wc -l < "$OUT/model-logs.txt") lines; last: $(tail -2 "$OUT/model-logs.txt" | one 200)"

echo; echo "## summary"; column -t -s $'\t' "$OUT/steps.tsv" | cut -c1-500
cat "$OUT/versions.txt"

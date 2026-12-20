#!/usr/bin/env bash
# Follows Docker's "Docker Compose Quickstart" word for word, all 7 steps, twice in a row:
#   pass A: Compose from Docker's apt repository; the stack is stopped with `docker compose down` from a second terminal
#   pass B: Compose from the install page's manual download; the stack is stopped with Ctrl+C, then `docker compose down`
# Guide: https://docs.docker.com/compose/gettingstarted/ (source read: guide-as-read/)
# Every file and command comes out of the guide's own code blocks (blocks.py). Anything marked [ours] is not in the guide.
# Needs Docker, python3, curl, script. No cloud account, no secrets, no sign-up.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
for t in docker python3 curl script; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done
B=$(mktemp -d); python3 blocks.py guide-as-read/gettingstarted.md "$B"
[ "$(ls "$B" | wc -l)" = 33 ] || { echo "LAB INCOMPLETE: guide has other code blocks than the 33 we mapped"; exit 1; }
rm -f /tmp/hold; mkfifo /tmp/hold; exec 8<>/tmp/hold          # [ours] a keyboard that says nothing, so commands get a terminal

clean() { sed -E 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b[()][A-Z0-9]//g; s/\r/\n/g' | grep -v '^[[:space:]]*$'; }
cmd() { sed -n "${2:-1}p" "$B/$1.console" | sed 's/^\$ //'; }   # the guide's command, without its "$ "
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
run() { echo; echo "## step $1 ($(date -u +%T))"; echo "\$ $2"; timeout 300 script -qec "$2" /tmp/o <&8 >/dev/null; RC=$?; O=$(clean < /tmp/o | grep -v '^Script \(started\|done\)'); echo "$O" | tail -n "${3:-60}"; echo "[exit $RC]"; }
get() { curl -s -m 5 -w ' [HTTP %{http_code}]' http://localhost:8000 | tr '\n' ' ' | sed -E 's/<!doctype.*<title>([^<]*)<.*(\[HTTP)/\1 \2/I' | tail -c 220; }
up() {  # start a foreground `up` in its own terminal; $1 step, $2 command, $3 seconds to wait for the page
  UPLOG="$OUT/up-$1.log"; rm -f /tmp/key; mkfifo /tmp/key; exec 9<>/tmp/key
  echo; echo "## step $1 ($(date -u +%T))"; echo "\$ $2    (in terminal 1)"
  script -qfec "$2" "$UPLOG.raw" <&9 >/dev/null & UP=$!
  FIRST=""; for i in $(seq 1 $((${3:-240}*4))); do   # [ours] wait for the first answer of any kind
    FIRST=$(get); case "$FIRST" in *"HTTP 000"*) kill -0 $UP 2>/dev/null || { echo "[ours] up ended by itself"; break; }; sleep 0.25;; *) break;; esac; done
  echo "first answer on http://localhost:8000 -> $FIRST"; }
stop() {  # $1 step, $2 the guide's down command
  [ "$PASS" = B ] && { echo; echo '[ours] Ctrl+C in terminal 1 first'; printf '\003' >&9; for i in $(seq 1 40); do kill -0 $UP 2>/dev/null || break; sleep 1; done; }
  run "$1" "$2"; local r=$RC; for i in $(seq 1 20); do kill -0 $UP 2>/dev/null || break; sleep 1; done
  if kill -0 $UP 2>/dev/null; then echo '[ours] terminal 1 was still running 20 s after down, Ctrl+C'; printf '\003' >&9; sleep 5; fi
  wait $UP 2>/dev/null; echo "terminal 1 ended with exit $?"; exec 9>&-
  clean < "$UPLOG.raw" > "$UPLOG"; rm -f "$UPLOG.raw"
  echo "--- terminal 1 of this step, last 45 lines (all of it: $(basename "$UPLOG"))"; grep -vE '^ *#[0-9]+ ' "$UPLOG" | awk '!s[$0]++' | tail -45; echo '---'
  RC=$r; echo "containers left: $(docker ps -aq --filter label=com.docker.compose.project=compose-demo | wc -l)"; }
img() { docker image inspect compose-demo-web -f '{{.Id}}' 2>&1 | cut -c8-19; }
synclog() { grep -aoiE '(Syncing|Rebuilding|service\(s\)|Watch).*' "$UPLOG" | awk '!s[$0]++' | head -6 | tr '\n' ';'; }

install_apt() {
  echo; echo '######## install page, "Install using the repository" (Ubuntu)'
  sudo mkdir -p /tmp/aside; sudo sh -c 'mv /etc/apt/sources.list.d/docker* /tmp/aside/ 2>/dev/null'   # [ours] so the repo is not listed twice
  # from docs.docker.com/engine/install/ubuntu/ step 1, with -y added [ours]
  sudo apt-get update -qq; sudo apt-get install -y -qq ca-certificates curl >/dev/null
  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  sudo chmod a+r /etc/apt/keyrings/docker.asc
  sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: $(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
  sudo apt-get update -qq
  sudo apt-get install -y docker-compose-plugin 2>&1 | tail -5; echo "[exit ${PIPESTATUS[0]}]"
  for p in ~/.docker/cli-plugins /usr/local/lib/docker/cli-plugins /usr/local/libexec/docker/cli-plugins; do   # [ours] a copy the runner image ships would win over apt's
    [ -e $p/docker-compose ] && { echo "[ours] moving the runner's own $p/docker-compose aside"; sudo mv $p/docker-compose /tmp/aside/compose-$RANDOM; }; done
  dpkg -S /usr/libexec/docker/cli-plugins/docker-compose
  docker compose version | tee -a "$OUT/versions.txt"; }
install_manual() {
  echo; echo '######## install page, "Install the plugin manually"'
  sed -n 's/^    \$ //p' guide-as-read/install-linux.md | grep -A2 '^DOCKER_CONFIG=' | sed 's/{{% param "compose_version" %}}/v5.6.0/' > /tmp/manual.sh   # v5.6.0 is what the site fills in on 20 Dec 2026
  echo 'chmod +x $DOCKER_CONFIG/cli-plugins/docker-compose' >> /tmp/manual.sh; cat /tmp/manual.sh; bash -e /tmp/manual.sh 2>/dev/null; echo "[exit $?]"
  docker compose version | tee -a "$OUT/versions.txt"; }

guide() {
  P=$PASS; cd "$(mktemp -d)"
  echo; echo "######## PASS $P, step 1: set up the project"
  eval "$(cmd 01 1)"; eval "$(cmd 01 2)"; pwd
  cp "$B/02.python" app.py; cp "$B/03.text" requirements.txt; cp "$B/04.dockerfile" Dockerfile; cp "$B/05.text" .env; cp "$B/06.text" .dockerignore; ls -A
  note "$P.1" 'create the project files' 0 'app.py, requirements.txt, Dockerfile, .env, .dockerignore' "$(ls -A | tr '\n' ' ')"

  echo; echo "######## PASS $P, step 2: define and start"
  cp "$B/07.yaml" compose.yaml
  up "$P.2.2" "$(cmd 08)" 300; F=$FIRST; R2=$(get); echo "refresh -> $R2"; R3=$(get); echo "refresh -> $R3"
  note "$P.2.3" 'docker compose up, open the page' 0 'Hello from Docker! I have been seen 1 time(s); the counter goes up on each visit' "$F / $R2 / $R3"
  echo ".env in the image? $(docker compose exec -T web sh -c 'ls -A /code | tr "\n" " "')"
  docker compose exec -T web python -c 'import sys,flask,redis;from importlib.metadata import version as v;print("python",sys.version.split()[0],"flask",v("flask"),"redis-py",v("redis"))' | tee -a "$OUT/versions.txt"
  docker compose exec -T redis redis-server --version | tee -a "$OUT/versions.txt"
  stop "$P.2.4" "$(cmd 10)"; note "$P.2.4" "$(cmd 10)" $RC 'stops the stack' "exit $RC, containers left $(docker ps -aq --filter label=com.docker.compose.project=compose-demo | wc -l)"

  echo; echo "[ours] the guide's two claims about this setup"
  docker compose up -d >/dev/null 2>&1; sleep 3; A1=$(get); docker compose stop >/dev/null 2>&1; docker compose start >/dev/null 2>&1; sleep 3; A2=$(get)
  note "$P.2x1" '[ours] up, visit, stop, start, visit' 0 'down then up resets the counter to zero; stop keeps the data' "after down and up: $A1; after stop and start: $A2"
  docker compose down >/dev/null 2>&1
  docker compose up -d --no-deps web >/dev/null 2>&1; sleep 4; C1=$(get); sleep 4; C2=$(get)
  S=$(docker inspect compose-demo-web-1 -f 'web is {{.State.Status}}, exit code {{.State.ExitCode}}, started {{.RestartCount}} more times')
  docker compose logs web 2>&1 | grep -E 'Error|Running on' | tail -4
  docker compose up -d redis >/dev/null 2>&1; sleep 4; C3=$(get); S2=$(docker inspect compose-demo-web-1 -f '{{.State.Status}}')
  note "$P.2x2" '[ours] start web with no Redis at all, visit, then start Redis' 0 "If Redis isn't ready yet, the Flask app fails to connect and crashes" "no Redis: $C1 / $C2; $S; after Redis starts: $C3 ($S2, same container)"
  docker compose down >/dev/null 2>&1

  echo; echo "######## PASS $P, step 3: health checks"
  cp "$B/11.yaml" compose.yaml
  up "$P.3.2" "$(cmd 12)" 120; F=$FIRST
  H=$(docker inspect compose-demo-redis-1 -f '{{range .State.Health.Log}}{{if eq .ExitCode 0}}{{.End}}{{"\n"}}{{end}}{{end}}' | head -1); W=$(docker inspect compose-demo-web-1 -f '{{.State.StartedAt}}'); echo "redis first healthy: $H"; echo "web started:         $W"
  stop "$P.3.3" "$(cmd 14)"
  note "$P.3.2" "$(cmd 12)" 0 'redis Healthy before web starts' "$(grep -o 'Container compose-demo-redis-1 *Healthy' "$UPLOG" | tail -1 | tr -s ' '); redis healthy $H, web started $W"
  note "$P.3.3" 'open the page, then down' $RC 'the app is still working' "$F"

  echo; echo "######## PASS $P, step 4: Compose Watch"
  cp "$B/15.yaml" compose.yaml
  up "$P.4.2" "$(cmd 16)" 120; F=$FIRST; R2=$(get); echo "refresh -> $R2"; I4=$(img); sleep 3
  S0=$(docker inspect compose-demo-web-1 -f '{{.State.StartedAt}}')
  NEW="$(cat "$B/17.python")" HOW=$P python3 - <<'PY'
import os
old = open("app.py").read(); lines = old.splitlines(True)
i = [n for n, l in enumerate(lines) if l.strip().startswith('return f"Hello from Docker!')][0]
lines[i] = "    " + os.environ["NEW"].strip() + "\n"; new = "".join(lines)
if os.environ["HOW"] == "A": open("app.py", "w").write(new)                 # saves in place, like nano
else: open("app.py.new", "w").write(new); os.replace("app.py.new", "app.py")  # writes a new file and renames it, like many editors
PY
  echo "saved app.py: $(grep return app.py)"
  for i in $(seq 1 40); do sleep 1; R=$(get); case "$R" in *"Compose Watch"*) break;; esac; done; echo "refresh ${i}s after saving -> $R"; R3=$(get); echo "refresh -> $R3"
  S1=$(docker inspect compose-demo-web-1 -f '{{.State.StartedAt}}'); echo "web started at: $S0 before the save, $S1 after"
  stop "$P.4.6" "$(cmd 19)"
  note "$P.4.4" 'save app.py while up --watch runs' 0 'Syncing service "web" after changes were detected' "$(synclog)"
  note "$P.4.5" 'refresh the page' 0 'the updated greeting appears without any restart, the counter still increments' "before $F / $R2; after $R / $R3; web container restarted: $([ "$S0" = "$S1" ] && echo no || echo yes)"

  echo; echo "######## PASS $P, step 5: named volume"
  cp "$B/20.yaml" compose.yaml; echo "app.py still says: $(grep return app.py)"
  up "$P.5.2" "$(cmd 16)" 120; F=$FIRST; R2=$(get); R3=$(get); sleep 3; R4=$(get); echo "refreshes -> $R2 / $R3 / $R4"; I5=$(img)
  note "$P.5.2" 'docker compose up --watch, refresh a few times' 0 'build up a count (the greeting is not mentioned)' "$F / $R2 / $R3 / $R4; image in step 4: $I4, now: $I5"
  stop "$P.5.3a" 'docker compose down'
  up "$P.5.3b" "$(cmd 16)" 120; F=$FIRST; echo "volume: $(docker volume ls -q | grep compose-demo)"
  note "$P.5.4" 'down, up --watch, open the page' 0 'the counter continues from where it left off' "before: $R4; after: $F"
  stop "$P.5.5" 'docker compose down -v'; note "$P.5.5" 'docker compose down -v' $RC 'removes named volumes along with the containers' "exit $RC, volumes left: $(docker volume ls -q | grep -c compose-demo_)"

  echo; echo "######## PASS $P, step 6: include"
  cp "$B/21.yaml" infra.yaml; cp "$B/22.yaml" compose.yaml
  up "$P.6.3" "$(cmd 23)" 120; F=$FIRST; R2=$(get)
  note "$P.6.3" "$(cmd 23)" 0 'everything still works (counter was reset in step 5)' "$F / $R2"
  echo '[ours] the rebuild rule: add a dependency to requirements.txt while watching'
  I0=$(img); sleep 3; echo requests >> requirements.txt; for i in $(seq 1 90); do sleep 1; docker compose exec -T web python -c 'import requests' 2>/dev/null && break; done
  sleep 2; X=$(docker compose exec -T web python -c 'import requests;print("requests",requests.__version__)' 2>&1 | tail -1); I1=$(img); R=$(get); echo "after ${i}s: $X; image $I0 -> $I1; page $R"
  stop "$P.6.4" "$(cmd 24)"
  note "$P.6x" '[ours] add a line to requirements.txt while up --watch runs' 0 'triggers a full image rebuild' "$X after ${i}s; image changed: $([ "$I0" = "$I1" ] && echo no || echo yes); page $R; log: $(synclog)"

  echo; echo "######## PASS $P, step 7: inspect and debug"
  run "$P.7a" "$(cmd 25)" 90
  note "$P.7a" "$(cmd 25)" $RC 'variables replaced; target, published, protocol; names prefixed compose-demo; both files in one view' "exit $RC; \${ left: $(grep -c '\${' <<<"$O"); $(grep -E 'published|target: 5000|protocol' <<<"$O" | tr -s ' ' | tr '\n' ','); $(grep -E 'name: ' <<<"$O" | tr -s ' ' | tr '\n' ','); redis service in view: $(grep -c 'image: redis:alpine' <<<"$O")"
  run "$P.7b" "$(cmd 26)" 12; U=$RC
  sleep 3; R=$(get); note "$P.7b" "$(cmd 26)" $U 'starts detached' "exit $U, page $R"
  for n in 27 28; do ( sleep 3; for k in 1 2 3; do get >/dev/null; sleep 1; done ) & V=$!
    run "$P.7c$n" "timeout --foreground -s INT 9 $(cmd $n)" 14   # [ours] Ctrl+C after 9 seconds
    note "$P.7c$n" "$(cmd $n)" $RC 'follows the log, Flask requests appear; Ctrl+C stops it, containers keep running' "GET lines: $(grep -c 'GET / ' <<<"$O"), redis lines: $(grep -c '^redis-1' <<<"$O"); running after: $(docker compose ps -q --status running | wc -l) of 2"; wait $V; done
  run "$P.7d" "$(cmd 29)"; note "$P.7d" "$(cmd 29)" $RC "$(tr '\n' ' ' < "$B/30.text")" "$(tr '\n' ' ' <<<"$O")"
  run "$P.7e" "$(cmd 31)"; note "$P.7e" 'exec web python ... r.ping()' $RC True "$O"
  L=$(get); run "$P.7f" "$(cmd 33)"; note "$P.7f" "$(cmd 33)" $RC 'the live value of the hit counter' "page: $L; redis-cli: $O"
  echo; echo '[ours] clean up this pass'; docker compose down -v --rmi all 2>&1 | tail -3; docker builder prune -af 2>/dev/null | tail -1; cd "$HERE"; }

echo 'guide: https://docs.docker.com/compose/gettingstarted/'
echo "read: 2026-12-20, docker/docs main 093ee5b6, file blob $(git hash-object guide-as-read/gettingstarted.md)"
echo "same as main now? $(curl -fsSL https://raw.githubusercontent.com/docker/docs/main/content/manuals/compose/gettingstarted.md | cmp -s - guide-as-read/gettingstarted.md && echo yes || echo NO)"
echo "run started $(date -u +%FT%TZ)"
{ . /etc/os-release; echo "$PRETTY_NAME $(uname -m)"; docker version --format 'docker {{.Server.Version}}, client {{.Client.Version}}'; docker buildx version; echo "runner's own: $(docker compose version)"; } 2>&1 | tee "$OUT/versions.txt"
PASS=A; install_apt; guide
PASS=B; install_manual; guide
echo; echo '## summary'; cat "$OUT/steps.tsv"; echo "LAB COMPLETE $(date -u +%FT%TZ)"; sleep 2

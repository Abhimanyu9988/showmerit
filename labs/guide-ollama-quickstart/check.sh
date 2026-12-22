#!/usr/bin/env bash
# Follows Ollama's Quickstart (https://docs.ollama.com/quickstart), the "Local" route, word for word, on a plain
# GitHub runner (Ubuntu, 4 CPUs, 16 GB, no GPU), then the "Run a model locally" section.
# Source read: guide-as-read/quickstart.mdx (blob 6832519 on ollama/ollama main 8a71c43, read 21 Dec 2026) and,
# for the Linux download, guide-as-read/linux.mdx (blob 1560146, same commit).
# Every command comes out of the page's own code blocks (blocks.py). Anything marked [ours] is not in the guide.
# Not run: the Cloud tab (needs a sign-in and an API key), desktop apps (macOS), the coding-agent launchers.
# No cloud account, no secrets, no sign-up.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
for t in curl python3 script timeout; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done
B=$(mktemp -d); python3 blocks.py guide-as-read/quickstart.mdx "$B"; L=$(mktemp -d); python3 blocks.py guide-as-read/linux.mdx "$L"
[ "$(ls "$B" | wc -l)" = 17 ] || { echo "LAB INCOMPLETE: the page has other code blocks than the 17 we mapped"; exit 1; }
grep -qx 'ollama pull gemma4:e2b' "$B/11.shell" && grep -qx 'ollama run gemma4:e2b' "$B/16.shell" || { echo "LAB INCOMPLETE: blocks moved"; exit 1; }

note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
clean() { sed -E 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\x1b[()][A-Z0-9]//g; s/\x1b\][^\a]*\a//g; s/\r/\n/g' | grep -av '^[[:space:]]*$'; }
now() { date +%s; }

echo "## the machine"; uname -a; . /etc/os-release; echo "$PRETTY_NAME"; nproc; free -g | head -2; df -h / | tail -1
{ echo "os: $PRETTY_NAME"; echo "cpus: $(nproc)"; echo "memory: $(free -g | awk '/Mem/{print $2}') GB"; echo "gpu: $(lspci 2>/dev/null | grep -ciE 'vga|3d|display') display devices (no GPU on GitHub's standard runners)"; } > "$OUT/versions.txt"
FREE=$(df -BG --output=avail / | tail -1 | tr -dc 0-9)
if [ "$FREE" -lt 20 ]; then   # [ours] room for the 7.2 GB model: remove the runner's preinstalled Android SDK, not used here
  echo "[ours] only ${FREE} GB free, removing /usr/local/lib/android"; sudo rm -rf /usr/local/lib/android; df -h / | tail -1; fi

echo; echo "######## step 1: Download Ollama (Linux), from the Linux page's Install section"
cat "$L/00.shell"; T=$(now)
timeout 600 bash "$L/00.shell" 2>&1 | tail -25; RC=${PIPESTATUS[0]}
V=$(ollama -v 2>&1 | tr '\n' ' '); echo "ollama -v: $V"; echo "ollama: $V" >> "$OUT/versions.txt"
note 1 "$(cat "$L/00.shell")" $RC 'installs Ollama' "exit $RC in $(( $(now)-T )) s; $V; service: $(systemctl is-active ollama 2>&1)"

echo; echo "######## step 2: 'get started from your terminal' (looked at only: it asks for choices; we answer none)"
cat "$B/00.shell"; rm -f /tmp/k0; mkfifo /tmp/k0; exec 7<>/tmp/k0
timeout 25 script -qfec "$(cat "$B/00.shell")" /tmp/o0 <&7 >/dev/null; RC=$?; exec 7>&-
clean < /tmp/o0 | grep -av '^Script \(started\|done\)' | awk '!s[$0]++' | head -40 > "$OUT/ollama-first-screen.txt"; cat "$OUT/ollama-first-screen.txt"
note 2 "$(cat "$B/00.shell")" $RC 'Follow the setup prompts. Sign in to use cloud models, or choose a local model.' "[ours] screen kept, nothing chosen; exit $RC (124 = still waiting after 25 s); first lines: $(head -6 "$OUT/ollama-first-screen.txt" | tr '\n' ' ' | tr -s ' ' | cut -c1-300)"

echo; echo "######## step 3: Local tab: 'On Linux, start the server with ollama serve if it is not already running'"
UP=$(curl -s -m 5 http://localhost:11434 2>&1); echo "server answers: $UP"
if [ "$UP" != "Ollama is running" ]; then echo '$ ollama serve   (it was not running)'; ollama serve > "$OUT/serve.log" 2>&1 & sleep 5; UP=$(curl -s -m 5 http://localhost:11434); fi
note 3 'ollama serve, only if not running' 0 'the local server is running' "$UP"

echo; echo "######## step 4: Download the model"
cat "$B/11.shell"; df -h / | tail -1; T=$(now)
timeout 900 bash "$B/11.shell" > /tmp/pull.raw 2>&1; RC=$?; S=$(( $(now)-T ))
clean < /tmp/pull.raw | awk '!s[$0]++' | tail -12
LIST=$(ollama list 2>&1); echo "$LIST"
SIZE=$(curl -s -m 10 http://localhost:11434/api/tags | python3 -c 'import json,sys
for m in json.load(sys.stdin)["models"]:
  if m["name"].startswith("gemma4:e2b"): print(m["size"], m["digest"][:12], m["details"].get("parameter_size"), m["details"].get("quantization_level"), m["details"].get("family"))' 2>&1)
echo "model: bytes digest params quant family = $SIZE"; echo "model gemma4:e2b: $SIZE" >> "$OUT/versions.txt"
DISK=$(sudo du -sb /usr/share/ollama/.ollama/models ~/.ollama/models 2>/dev/null | awk '{s+=$1} END{print s}')
note 4 "$(cat "$B/11.shell")" $RC 'The model download is about 7.2 GB.' "exit $RC in ${S} s; size $(awk '{printf "%.2f GB (%s bytes)", $1/1e9, $1}' <<<"$SIZE"); on disk $(awk '{printf "%.2f GB", $1/1e9}' <<<"$DISK"); $(grep -a 'gemma4' <<<"$LIST" | tr -s ' ')"

# The four local requests. The guide names where the answer is in each reply.
answer() { python3 - "$1" "$2" <<'PY'
import json, sys
kind, path = sys.argv[1], sys.argv[2]
try: d = json.load(open(path))
except Exception as e: print("NOT JSON:", open(path).read()[:300].replace("\n", " ")); sys.exit()
think = ""
if kind == "api":
    m = d.get("message", {}); a = m.get("content", ""); think = m.get("thinking", "")
    extra = f"eval {d.get('eval_count')} tokens in {d.get('eval_duration',0)/1e9:.1f} s, load {d.get('load_duration',0)/1e9:.1f} s, total {d.get('total_duration',0)/1e9:.1f} s"
elif kind == "chat":
    m = (d.get("choices") or [{}])[0].get("message", {}); a = m.get("content", ""); think = m.get("reasoning", "")
    extra = f"usage {d.get('usage')}"
elif kind == "responses":
    a = " ".join(c.get("text", "") for o in d.get("output", []) if o.get("type") == "message" for c in o.get("content", []) if c.get("type") == "output_text")
    think = " ".join(str(o) for o in d.get("output", []) if o.get("type") == "reasoning")
    extra = f"output item types {[o.get('type') for o in d.get('output', [])]}, status {d.get('status')}"
else:
    a = " ".join(c.get("text", "") for c in d.get("content", []) if c.get("type") == "text")
    think = " ".join(c.get("thinking", "") for c in d.get("content", []) if c.get("type") == "thinking")
    extra = f"content block types {[c.get('type') for c in d.get('content', [])]}, stop {d.get('stop_reason')}"
if "error" in d: print("ERROR:", d["error"])
print(f"answer: {a.strip()[:300]!r} | thinking: {len(think)} chars | {extra}".replace("\n", " "))
PY
}
req() {  # $1 step, $2 block, $3 kind, $4 where the guide says the answer is
  echo; echo "######## step $1: send a request ($3)"; cat "$B/$2.shell"; T=$(now)
  timeout 420 bash "$B/$2.shell" > "$OUT/reply-$3.json" 2> /tmp/err; RC=$?; S=$(( $(now)-T ))
  A=$(answer "$3" "$OUT/reply-$3.json"); echo "$A"; [ -s /tmp/err ] && tail -c 300 /tmp/err
  note "$1" "$(head -1 "$B/$2.shell")" $RC "an answer in $4" "exit $RC in ${S} s; $A"; }
req 5 12 api 'message.content'
echo "ollama ps:"; ollama ps 2>&1 | tee "$OUT/ollama-ps.txt"
req 6 13 chat 'choices[0].message.content'
req 7 14 responses 'the output_text content blocks inside output'
req 8 15 messages 'text blocks from content'

echo; echo "######## step 9: Run a model locally"
cat "$B/16.shell"; rm -f /tmp/k1; mkfifo /tmp/k1; exec 7<>/tmp/k1; T=$(now)
script -qfec "$(cat "$B/16.shell")" /tmp/o1 <&7 >/dev/null & RUN=$!
for i in $(seq 1 240); do clean < /tmp/o1 2>/dev/null | grep -aq '>>> ' && break; kill -0 $RUN 2>/dev/null || break; sleep 1; done
READY=$(( $(now)-T )); N=$(clean < /tmp/o1 | grep -ac 'Send a message'); echo "[ours] chat prompt after ${READY} s; typing a question"
printf 'Say hello in one sentence.\r' >&7; T2=$(now)                 # [ours] the question is the page's own example text
for i in $(seq 1 400); do [ "$(clean < /tmp/o1 | grep -ac 'Send a message')" -gt "$N" ] && break; kill -0 $RUN 2>/dev/null || break; sleep 1; done
GOT=$(( $(now)-T2 )); echo "[ours] answer finished after ${GOT} s; typing /bye"
printf '/bye\r' >&7
for i in $(seq 1 30); do kill -0 $RUN 2>/dev/null || break; sleep 1; done
if kill -0 $RUN 2>/dev/null; then echo '[ours] still running 30 s after /bye'; kill $RUN; fi
wait $RUN 2>/dev/null; RC=$?; exec 7>&-
clean < /tmp/o1 | grep -av '^Script \(started\|done\)' > "$OUT/ollama-run.txt"; tail -25 "$OUT/ollama-run.txt"
ANS=$(awk '/Say hello in one sentence/{f=1;next} /Send a message/{f=0} f' "$OUT/ollama-run.txt" | awk '!s[$0]++' | tr '\n' ' ' | tr -s ' ' | cut -c1-300)
note 9 "$(cat "$B/16.shell")" $RC 'starts a chat; Type /bye to leave' "chat prompt after ${READY} s; answer after ${GOT} s: '$ANS'; ended with exit $RC after /bye"

echo; echo "## what the server logged (last 30 lines)"; sudo journalctl -u ollama --no-pager 2>/dev/null | tail -30 | cut -c1-300
echo; echo "## summary"; column -t -s $'\t' "$OUT/steps.tsv" | cut -c1-400
cat "$OUT/versions.txt"

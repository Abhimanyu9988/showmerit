#!/usr/bin/env bash
# "Address already in use": one Python web server already holds port 8080, a second one can't start.
# A small free model on the same machine (Ollama, gemma4:e2b) is asked twice, and the commands it gives are run as given.
# TEST 1 = its first command. TEST 2 = its answer after it sees what TEST 1 printed. Then the second server is started again.
# Plain GitHub runner, no cloud account, no secrets, throwaway machine.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); exec > >(tee "$OUT/run.log") 2>&1
MODEL=gemma4:e2b
. /etc/os-release; echo "$PRETTY_NAME, $(python3 --version)"
[ "$(df -BG --output=avail / | tail -1 | tr -dc 0-9)" -ge 20 ] || sudo rm -rf /usr/local/lib/android
curl -fsSL https://ollama.com/install.sh | sh >/dev/null 2>&1; ollama -v; ollama pull $MODEL >/dev/null 2>&1 || { echo "LAB INCOMPLETE: model"; exit 1; }
ollama list
python3 lab.py "$OUT" $MODEL

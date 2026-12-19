#!/usr/bin/env bash
# Which LiteLLM version do you really get after the security releases of 18 Dec 2026?
# Versions and settings only. Nothing here calls a LiteLLM server or tries any of the bugs.
#   1. pip: the proxy next to a package that also depends on LiteLLM
#   2. the container images behind the moving tags
#   3. the Helm chart and the compose file of the project
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT/logs"
date -u +"start %F %T UTC" | tee "$OUT/when.txt"

docker run --rm -v "$HERE:/lab:ro" -v "$OUT:/out" python:3.12-slim bash -c '
  pip install -q -U pip uv >/dev/null 2>&1; python --version; pip --version; uv --version
  python /lab/pip_cases.py' 2>&1 | tee "$OUT/pip-run.txt"
date -u +"pip part done %F %T UTC" | tee -a "$OUT/when.txt"

# --- images
IMG=$OUT/images.tsv; printf 'image\tversion inside\tstate\tfix code in image\n' > "$IMG"
DIG=$OUT/image-digests.tsv; printf 'image\tdigest\tcreated\n' > "$DIG"
declare -A seen
for repo in ghcr.io/berriai/litellm ghcr.io/berriai/litellm-database ghcr.io/berriai/litellm-non_root docker.litellm.ai/berriai/litellm docker.io/litellm/litellm; do
  for tag in latest main-latest main-stable v1.114.1 v1.114.2; do
    ref=$repo:$tag
    d=$(docker buildx imagetools inspect "$ref" --format '{{.Manifest.Digest}}' 2>"$OUT/logs/inspect.err") || { printf '%s\tno such tag\t-\t-\n' "$ref" >> "$IMG"; printf '%s\t%s\t-\n' "$ref" "$(tr '\n\t' '  ' < "$OUT/logs/inspect.err" | cut -c1-160)" >> "$DIG"; continue; }
    if [ -z "${seen[$d]:-}" ]; then
      if docker pull -q "$repo@$d" >/dev/null 2>"$OUT/logs/pull.err"; then
        c=$(docker image inspect "$repo@$d" --format '{{.Created}}')
        v=$(docker run --rm --network none --entrypoint sh "$repo@$d" -c 'for p in /app/.venv/bin/python python3 python; do $p -c "
import importlib.metadata as m, importlib.util as u, pathlib
root=pathlib.Path(u.find_spec(\"litellm\").origin).parent
fix=any(\"parse_request_body_like_route\" in f.read_text(errors=\"ignore\") for f in (root/\"proxy\").rglob(\"*.py\"))
print(m.version(\"litellm\"), \"yes\" if fix else \"no\")" 2>/dev/null && exit 0; done; echo "unreadable unreadable"' 2>/dev/null | tail -1)
        docker image rm -f "$repo@$d" >/dev/null 2>&1; docker image prune -af >/dev/null 2>&1
      else v="pull-failed -"; c=-; fi
      seen[$d]="$v|$c"
    fi
    v=${seen[$d]%%|*}; c=${seen[$d]#*|}
    ver=${v%% *}; fix=${v##* }
    printf '%s\t%s\t%s\t%s\n' "$ref" "$ver" "$(python3 "$HERE/state.py" "$ver")" "$fix" >> "$IMG"
    printf '%s\t%s\t%s\n' "$ref" "$d" "$c" >> "$DIG"
  done
done
cat "$IMG"; cat "$DIG"
date -u +"images done %F %T UTC" | tee -a "$OUT/when.txt"

# --- the project's own chart and compose file
H=$OUT/chart-and-compose.txt; : > "$H"
helm show chart oci://ghcr.io/berriai/litellm-helm 2>&1 | grep -E '^(name|version|appVersion):|rror' >> "$H"
helm template t oci://ghcr.io/berriai/litellm-helm 2>/dev/null | grep -E 'image:' | sort -u >> "$H"
for f in docker-compose.yml README.md; do echo "## $f on main"; curl -fsSL "https://raw.githubusercontent.com/BerriAI/litellm/main/$f" | grep -nE 'berriai/litellm|litellm/litellm|pip install|uv tool install' ; done >> "$H" 2>&1
cat "$H"

rm -f "$OUT/logs/inspect.err" "$OUT/logs/pull.err"
( cd "$OUT" && sha256sum pip.tsv images.tsv chart-and-compose.txt | tee hashes.txt )
date -u +"end %F %T UTC" | tee -a "$OUT/when.txt"

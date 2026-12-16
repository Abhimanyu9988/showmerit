#!/usr/bin/env bash
# Records what the Kubernetes project publishes about a release: the download server's version files, the GitHub release,
# the announcement and the changelog's upgrade notes. Never stops the lab: a page that can't be read is written down as such.
# Usage: bash release-source.sh <version> <output folder>
set -uo pipefail
v=$1 out=$2 minor=$(echo "$1" | grep -oE '1\.[0-9]+')
auth=(); [ -n "${GITHUB_TOKEN:-}" ] && auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
{
  echo "checked: $(date -u +%FT%TZ)"
  for f in stable.txt "stable-$minor.txt"; do echo "https://dl.k8s.io/release/$f: $(curl -fsSL -m 30 "https://dl.k8s.io/release/$f" || echo unreadable)"; done
  echo "GitHub release:"
  curl -fsSL -m 30 "${auth[@]}" "https://api.github.com/repos/kubernetes/kubernetes/releases/tags/$v" \
    | jq '{tag_name,name,published_at,prerelease,draft,html_url,body:(.body // "" | .[0:1500])}' || echo "unreadable"
} > "$out/release.txt" 2>&1
cat "$out/release.txt"
text() { python3 -I -c 'import html,re,sys
t=sys.stdin.read(); m=re.search(r"<main.*?</main>",t,re.S); t=m.group(0) if m else t
t=re.sub(r"<(script|style).*?</\1>","",t,flags=re.S); t=re.sub(r"<h([1-6])[^>]*>",lambda m:"\n"+"#"*int(m.group(1))+" ",t)
t=re.sub(r"</(p|li|h[1-6]|div|tr)>","\n",t); t=html.unescape(re.sub(r"<[^>]+>","",t)); print(re.sub(r"\n\s*\n+","\n",t))'; }
blog=$(date -u +%Y)/12/16/kubernetes-v${minor/./-}-release
{
  echo "source: https://kubernetes.io/blog/$blog/"
  curl -fsSL -m 30 "https://kubernetes.io/blog/$blog/" | text | grep -iE '^#|feature gate|websocket|kuberc|cgroup|deprecat|remov|swap|pod-level|December|no longer' | cut -c1-700 | head -120
} > "$out/release-blog.txt" 2>&1
{
  echo "source: https://github.com/kubernetes/kubernetes/blob/master/CHANGELOG/CHANGELOG-$minor.md (the section for $v)"
  curl -fsSL -m 60 "https://raw.githubusercontent.com/kubernetes/kubernetes/master/CHANGELOG/CHANGELOG-$minor.md" \
    | awk -v h="# $v" '$0==h{p=1} p&&/^# v/&&$0!=h{exit} p' \
    | awk '/^## Urgent Upgrade Notes/{p=1} /^### Deprecation/{p=1} /^### (API Change|Feature)/{p=0} /^## Dependencies/{p=0} p' | cut -c1-900 | sed -n "1,150p"
} > "$out/release-changelog.txt" 2>&1
wc -l "$out"/release*.txt

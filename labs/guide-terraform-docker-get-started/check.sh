#!/usr/bin/env bash
# Follows HashiCorp's "Get Started - Docker" Terraform tutorials word for word, in order, on a fresh Ubuntu runner:
#   Install Terraform (Linux, Ubuntu/Debian tab) -> Build -> Change -> Destroy -> Define input variables -> Query data with outputs
# Collection: https://developer.hashicorp.com/terraform/tutorials/docker-get-started (read 25 Dec 2026)
# Every command and file comes out of the pages' own code blocks (guide-as-read/<page>/NN.txt, pulled by blocks.py).
# Anything marked [ours] is not in the guide. Needs Docker, python3, curl, sudo. No cloud account, no secrets, no sign-up.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD; G=$HERE/guide-as-read
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
for t in docker python3 curl sudo; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done
BASE=https://developer.hashicorp.com/terraform/tutorials/docker-get-started
PAGES="install-cli docker-build docker-change docker-destroy docker-variables docker-outputs"

clean() { sed -E 's/\x1b\[[0-9;?]*[a-zA-Z]//g; s/\r//g'; }
# the guide's command from a block: every line that starts with "$ ", plus its backslash continuation lines
cmd() { python3 -I - "$G/$1/$2.txt" <<'PY'
import sys
out=[]; cont=False
for l in open(sys.argv[1]).read().splitlines():
    if l.startswith("$ ") or cont:
        out.append(l[2:] if l.startswith("$ ") and not cont else l); cont=l.endswith("\\")
print("\n".join(out))
PY
}
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
# run a command; $1 step id, $2 command, $3 text to type at the prompt (optional) [ours: typed through a pipe]
run() { echo; echo "## step $1 ($(date -u +%T))"; echo "\$ $2"; [ -n "${3:-}" ] && echo "  (typed at the prompt: $3) [ours: piped]"
  if [ -n "${3:-}" ]; then printf '%s\n' "$3" | timeout 600 bash -c "$2" > "$OUT/$1.out" 2>&1; RC=$?; else timeout 600 bash -c "$2" < /dev/null > "$OUT/$1.out" 2>&1; RC=$?; fi
  clean < "$OUT/$1.out" > "$OUT/$1.txt"; rm -f "$OUT/$1.out"; O=$(cat "$OUT/$1.txt"); echo "$O" | tail -n "${4:-40}"; echo "[exit $RC]"; }
has() { grep -qF -- "$1" <<<"$O" && echo yes || echo no; }
line() { grep -E -- "$1" <<<"$O" | head -1 | sed -E 's/^ +//'; }
page() { rm -f /tmp/pg; curl -s -m 5 -o /tmp/pg -w '%{http_code}' "http://localhost:$1"; echo " $(grep -o '<title>[^<]*' /tmp/pg 2>/dev/null | sed 's/<title>//')"; }
imgattrs() { awk '/resource "docker_image" "nginx"/{f=1;next} f&&/^ *}/{f=0} f' <<<"$O" | grep -oE '^[ +~-]*[a-z_]+ +=' | tr -d ' +~=-' | tr '\n' ' '; }

echo "guide: $BASE (Install, Build, Change, Destroy, Variables, Outputs)"
echo "read: 2026-12-25; page dates (updated_at in each page's own data):"; for p in $PAGES; do echo "  $p: $(grep updated_at "$G/$p/meta.txt" | cut -d' ' -f2)"; done
echo "[ours] are the pages the same now as when we read them (every code block)?"
LIVE=$(mktemp -d); SAME=yes
for p in $PAGES; do curl -fsSL -m 30 "$BASE/$p" -o "$LIVE/$p.html" && python3 -I blocks.py "$LIVE/$p.html" "$LIVE/$p" >/dev/null || { echo "  $p: could not fetch"; SAME=unknown; continue; }
  d=$(diff -r -x meta.txt "$G/$p" "$LIVE/$p" | head -5); [ -z "$d" ] && echo "  $p: same" || { echo "  $p: CHANGED"; echo "$d"; SAME=no; }; done
echo "run started $(date -u +%FT%TZ)"
{ . /etc/os-release; echo "$PRETTY_NAME $(uname -m), $(nproc) CPUs"; docker version --format 'docker {{.Server.Version}}'; echo "terraform on the runner before we start: $(type -ap terraform | tr '\n' ' ')"; } 2>&1 | tee "$OUT/versions.txt"
for f in $(type -ap terraform 2>/dev/null); do echo "[ours] moving the runner's own $f aside, so the guide's install is what we test"; sudo mv "$f" "$f.runner"; done
hash -r

echo; echo "######## 1. Install Terraform (Linux, Ubuntu/Debian tab)"
run I.1 "$(cmd install-cli 04)" "" 3; note I.1 "$(cmd install-cli 04)" $RC 'system up to date, gnupg and software-properties-common installed' "exit $RC"
run I.2 "$(cmd install-cli 05)"; note I.2 'wget the HashiCorp GPG key | gpg --dearmor | sudo tee keyring' $RC 'key installed' "exit $RC, keyring $(stat -c %s /usr/share/keyrings/hashicorp-archive-keyring.gpg 2>/dev/null) bytes"
run I.3 "$(cmd install-cli 06)"; note I.3 'gpg --fingerprint of the keyring' $RC 'uid HashiCorp Security (HashiCorp Package Signing) <security+packaging@hashicorp.com>' "$(line 'uid') | fingerprint $(sed -n '/^pub/{n;p}' <<<"$O" | tr -s ' ')"
run I.4 "$(cmd install-cli 08)"; note I.4 'echo "deb ..." | sudo tee hashicorp.list' $RC 'repository added' "$O"
run I.5 "$(cmd install-cli 09)" "" 5; note I.5 "$(cmd install-cli 09)" $RC 'apt downloads the package information from the HashiCorp repository' "exit $RC; $(line 'apt.releases.hashicorp.com') $(grep -ciE '^(E:|W:|Err)' <<<"$O") errors/warnings"
run I.6 "$(cmd install-cli 10)" "" 8; I6=$RC
if [ $I6 -ne 0 ] || ! command -v terraform >/dev/null; then note I.6 "$(cmd install-cli 10)" $I6 'Terraform installed' "exit $I6: $(tail -2 <<<"$O" | tr '\n' ' ')"
  echo "[ours] the same with -y"; run I.6y 'sudo apt-get install -y terraform' "" 5; note I.6y '[ours] sudo apt-get install -y terraform' $RC 'Terraform installed' "exit $RC"
else note I.6 "$(cmd install-cli 10)" $I6 'Terraform installed' "exit $I6, $(command -v terraform), $(terraform version | head -1)"; fi
hash -r; terraform version 2>&1 | tee -a "$OUT/versions.txt"; dpkg -l terraform 2>/dev/null | tail -1 | tee -a "$OUT/versions.txt"
run I.7 "$(cmd install-cli 30)" "" 8; note I.7 "$(cmd install-cli 30)" $RC 'Usage: terraform [global options] <subcommand> [args] ... Main commands:' "first line: $(head -1 <<<"$O"); Main commands: $(has 'Main commands:')"
run I.8 "$(cmd install-cli 31)" "" 3; note I.8 "$(cmd install-cli 31)" $RC 'help for terraform plan' "exit $RC, first line: $(head -1 <<<"$O")"
run I.9 "$(cmd install-cli 32)"; note I.9 "$(cmd install-cli 32)" $RC '~/.bashrc exists' "exit $RC"
run I.10 "$(cmd install-cli 34)"; note I.10 "$(cmd install-cli 34)" $RC 'autocomplete installed (restart the shell)' "exit $RC; $O; in ~/.bashrc: $(grep -c terraform ~/.bashrc)"

echo; echo "######## 2. Build infrastructure"
W=$(mktemp -d); cd "$W"
run B.1 "$(cmd docker-build 01) && $(cmd docker-build 02) && $(cmd docker-build 03) && pwd && ls"; cd learn-terraform-docker-container || { echo "LAB INCOMPLETE: no project folder"; exit 1; }
cp "$G/docker-build/04.txt" main.tf; echo "main.tf: the Mac or Linux block, pasted as is"; cat main.tf
note B.1 'mkdir, cd, touch main.tf, paste the configuration' 0 'main.tf with the Mac or Linux block' "$(wc -l < main.tf) lines"
run B.2 "$(cmd docker-build 06)" "" 30
note B.2 "$(cmd docker-build 06)" $RC 'Installing kreuzwerker/docker v4.2.0... Installed kreuzwerker/docker v4.2.0 (self-signed, key ID BD080C4571C6104C) ... Terraform has been successfully initialized!' "$(line 'Installed kreuzwerker') | $(line 'successfully initialized')"
grep -A1 'provider "registry.terraform.io/kreuzwerker/docker"' .terraform.lock.hcl | tail -1 | sed 's/^ */provider in lock file: /' | tee -a "$OUT/versions.txt"
cp main.tf /tmp/main.before-fmt
run B.3 "$(cmd docker-build 07)"; note B.3 "$(cmd docker-build 07)" $RC "your configuration file was already formatted correctly, so Terraform won't return any file names" "printed: '$(tr '\n' ' ' <<<"$O")'; file changed: $(cmp -s main.tf /tmp/main.before-fmt && echo no || echo "yes: $(diff /tmp/main.before-fmt main.tf | grep '^>' | tr -s ' ' | tr '\n' ' ')")"
run B.4 "$(cmd docker-build 08)"; note B.4 "$(cmd docker-build 08)" $RC 'Success! The configuration is valid.' "$O"
run B.5 "$(cmd docker-build 09)" yes 15
note B.5 "$(cmd docker-build 09)" $RC 'Plan: 2 to add, 0 to change, 0 to destroy. ... Apply complete! Resources: 2 added, 0 changed, 0 destroyed.' "$(line '^Plan:') | $(line 'Apply complete')"
note B.5i 'the planned docker_image attributes' $RC 'id, keep_locally, latest, name, output' "$(imgattrs)"
note B.5w '[ours] curl localhost:8000' 0 'Visit localhost:8000 in your web browser to verify the container started' "$(page 8000)"
run B.6 "$(cmd docker-build 11)" "" 12
note B.6 "$(cmd docker-build 11)" $RC 'docker_image.nginx shows id, keep_locally, latest, name; id = "sha256:<image>nginx:latest"' "$(imgattrs) | $(awk '/resource "docker_image"/{f=1} f' <<<"$O" | grep -E '^ *id ' | head -1 | tr -s ' ')"
run B.7 "$(cmd docker-build 12)"; note B.7 "$(cmd docker-build 12)" $RC 'docker_container.nginx docker_image.nginx' "$(tr '\n' ' ' <<<"$O")"
terraform providers 2>&1 | tee -a "$OUT/versions.txt" >/dev/null

echo; echo "######## 3. Change infrastructure"
echo "Prerequisites: same main.tf (the Change page's block differs only in spacing), init and apply already done"
python3 -I - <<'PY'
import re
s = open("main.tf").read()
n = re.sub(r"(resource \"docker_container\" \"nginx\" \{.*?external = )8000", r"\g<1>8080", s, count=1, flags=re.S)
assert n != s; open("main.tf", "w").write(n)
PY
echo "edited: replaced ports.external 8000 with 8080 (the only red/green line of the snippet)"; grep -n external main.tf
run C.1 "$(cmd docker-change 04)" yes 14
note C.1 "$(cmd docker-change 04)" $RC '-/+ ... external = 8000 -> 8080 # forces replacement ... Plan: 1 to add, 0 to change, 1 to destroy. ... Apply complete! Resources: 1 added, 0 changed, 1 destroyed.' "$(line 'external += 8000 -> 8080') | $(line '^Plan:') | $(line 'Apply complete')"
note C.1w '[ours] curl localhost:8080 and 8000' 0 'nginx now on 8080' "8080: $(page 8080); 8000: $(page 8000)"
echo; echo "[ours] side check: the snippet's own context lines (image = docker_image.nginx.latest, hostname) pasted as shown, in a copy"
S=$(mktemp -d); cp -r main.tf .terraform .terraform.lock.hcl "$S"/; ( cd "$S"
  python3 -I - "$G/docker-change/05.txt" <<'PY'
import re, sys
snip = "".join(l[1:] if l.startswith("+") else l for l in open(sys.argv[1]).read().splitlines(True) if not l.startswith("-"))
s = open("main.tf").read()
open("main.tf", "w").write(re.sub(r'resource "docker_container" "nginx" \{.*\n\}\n?', snip, s, count=1, flags=re.S))
PY
  awk '/resource "docker_container"/,0' main.tf
  run C.x 'terraform validate' "" 20; note C.x '[ours] terraform validate with the snippet pasted as shown' $RC '(the snippet is context for a one-line change)' "$(tr '\n' ' ' <<<"$O" | tr -s ' ' | cut -c1-400)"
  echo "[ours] what docker_image exports in this provider version (terraform providers schema -json)"
  A=$(terraform providers schema -json | python3 -Ic 'import json,sys; d=json.load(sys.stdin); r=[v for k,v in d["provider_schemas"].items() if k.endswith("kreuzwerker/docker")][0]["resource_schemas"]["docker_image"]["block"]; print(" ".join(sorted(r["attributes"])))')
  echo "$A"; note C.s '[ours] docker_image attributes in the provider schema' 0 'the page shows latest and output' "$A; latest there: $(grep -qw latest <<<"$A" && echo yes || echo no)"
  echo "[ours] workaround: the same snippet with docker_image.nginx.image_id (what main.tf on every page uses)"
  sed -i 's/docker_image\.nginx\.latest/docker_image.nginx.image_id/' main.tf; grep -n 'image *=' main.tf
  run C.y 'terraform validate && terraform plan' "" 6; note C.y '[ours] the snippet with .image_id: validate and plan' $RC 'valid; plans (a copy without state, so it plans 2 to add)' "$(line 'Success!') | $(line '^Plan:')" )

echo; echo "######## 4. Destroy infrastructure"
run D.1 "$(cmd docker-destroy 01)" yes 12
note D.1 "$(cmd docker-destroy 01)" $RC 'Plan: 0 to add, 0 to change, 2 to destroy. ... Destroy complete! Resources: 2 destroyed.' "$(line '^Plan:') | $(line 'Destroy complete')"
note D.1i 'the docker_image attributes in the destroy plan' $RC 'id, keep_locally, latest, name' "$(imgattrs)"
note D.1d '[ours] docker ps -a, docker images nginx' 0 'container and image gone (keep_locally = false)' "containers named tutorial: $(docker ps -aq --filter name=tutorial | wc -l); nginx images: $(docker images -q nginx | wc -l)"

echo; echo "######## 5. Define input variables"
echo "[ours] does main.tf match the page's Prerequisites block?"; D=$(diff -w main.tf "$G/docker-variables/01.txt"); note V.0 '[ours] diff -w main.tf with the page' 0 'Ensure that your configuration matches this' "$([ -z "$D" ] && echo 'matches (ignoring spaces)' || echo "differs: $D")"
cp "$G/docker-variables/03.txt" variables.tf
python3 -I - <<'PY'
s = open("main.tf").read(); n = s.replace('  name  = "tutorial"', '  name  = var.container_name', 1); assert n != s; open("main.tf", "w").write(n)
PY
echo 'variables.tf created; main.tf: name = var.container_name'
run V.1 "$(cmd docker-variables 05)" yes 10
note V.1 "$(cmd docker-variables 05)" $RC 'Refreshing state of the image and container; -/+ destroy and then create replacement; Plan: 1 to add, 0 to change, 1 to destroy.' "refreshing: $(grep -c 'Refreshing state' <<<"$O"); $(line '^Plan:') | $(line 'Apply complete')"
note V.1n '[ours] docker ps name' 0 'ExampleNginxContainer' "$(docker ps --format '{{.Names}} {{.Ports}}' | tr '\n' ' ')"
run V.2 "$(cmd docker-variables 06)" yes 10
note V.2 "$(cmd docker-variables 06)" $RC 'Plan: 1 to add, 0 to change, 1 to destroy. ... Apply complete! Resources: 1 added, 0 changed, 1 destroyed.' "$(line '^Plan:') | $(line 'Apply complete')"
note V.2n '[ours] docker ps name' 0 'YetAnotherName' "$(docker ps --format '{{.Names}} {{.Ports}}' | tr '\n' ' ')"

echo; echo "######## 6. Query data with outputs"
D=$(diff -w <(cat main.tf; echo; cat variables.tf) <(grep -v '^# ' "$G/docker-outputs/01.txt")); note O.0 '[ours] diff -w main.tf + variables.tf with the page' 0 'Ensure that your configuration matches this' "$([ -z "$(grep '^[<>] *[^ ]' <<<"$D")" ] && echo 'matches (ignoring spaces and blank lines)' || echo "differs: $(tr '\n' ' ' <<<"$D")")"
run O.1 "$(cmd docker-outputs 03)" "" 3; note O.1 "$(cmd docker-outputs 03)" $RC 'initialized' "$(line 'successfully initialized')"
run O.2 "$(cmd docker-outputs 04)" yes 10; note O.2 "$(cmd docker-outputs 04)" $RC '(no output shown) Apply the configuration before continuing' "$(line '^Plan:|No changes') | $(line 'Apply complete')"
cp "$G/docker-outputs/05.txt" outputs.tf; echo 'outputs.tf created'
run O.3 "$(cmd docker-outputs 06)" yes 20
note O.3 "$(cmd docker-outputs 06)" $RC '-/+ docker_container.nginx must be replaced; Plan: 1 to add, 0 to change, 1 to destroy.; Changes to Outputs: + container_id, + image_id = "sha256:<image>nginx:latest"; Apply complete! Resources: 1 added, 0 changed, 1 destroyed.' "$(line 'must be replaced|No changes') | $(line '^Plan:') | outputs changes: $(has 'Changes to Outputs:') | $(line '^ *\+ image_id') | $(line 'Apply complete')"
run O.4 "$(cmd docker-outputs 07)"; note O.4 "$(cmd docker-outputs 07)" $RC 'container_id = "<id>"; image_id = "sha256:<image>nginx:latest"' "$(tr '\n' ' ' <<<"$O")"
run O.5 "$(cmd docker-outputs 08)" yes 12
note O.5 "$(cmd docker-outputs 08)" $RC 'Plan: 0 to add, 0 to change, 2 to destroy.; Changes to Outputs: - container_id, - image_id; Destroy complete! Resources: 2 destroyed.' "$(line '^Plan:') | outputs changes: $(has 'Changes to Outputs:') | $(line 'Destroy complete')"
note O.5d '[ours] docker ps -a, docker images nginx' 0 'container and image gone' "containers: $(docker ps -aq | wc -l); nginx images: $(docker images -q nginx | wc -l)"
cd "$HERE"

echo; echo '## versions'; cat "$OUT/versions.txt"
echo; echo '## summary'; cat "$OUT/steps.tsv"; echo "LAB COMPLETE $(date -u +%FT%TZ)"

#!/usr/bin/env bash
# Runs inside the official golang image. Nothing built here is ever started, so no API key is needed.
set -u
R=/out/results.tsv; L=/out/run.log; P=/lab/programs
A=github.com/anthropics/anthropic-sdk-go; O=github.com/openai/openai-go
export GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-buildvcs=false
G=$(go env GOVERSION); echo "== $G $(go env GOOS/GOARCH)"
row() { (IFS=$'\t'; echo "$*") | tee -a "$R"; }
new() { rm -rf /w; mkdir /w; cd /w; go mod init example.com/app >/dev/null 2>&1; } # a fresh project
prog() { # program, old module path, new module path
  sed "s#\"$2\([/\"]\)#\"$3\1#" "$P/$1.go" > main.go; }
size() { # sdk, module path, version, program
  local t v=- b s
  new; if [ "$1" = none ]; then cp $P/none.go main.go; else prog "$4" "$5" "$2"
    go get "$2@$3" >g 2>&1 || { cat g; row size "$G" "$1" "$3" - "GET FAILED"; return; }
    v=$(go list -m -f '{{.Version}}' "$2"); fi
  go mod tidy >g 2>&1 || cat g
  for t in plain with-html-template; do
    [ $t = plain ] || cp $P/template.txt template.go
    if go build -trimpath -o b . >g 2>&1 && go build -trimpath -ldflags='-s -w' -o s . >>g 2>&1; then
      row size "$G" "$1" "$v" $t "$(stat -c %s b)" "$(stat -c %s s)" "$(gzip -nc s | wc -c)"
    else head -20 g; row size "$G" "$1" "$v" $t "BUILD FAILED"; fi
  done; }

row part go sdk version program bytes bytes_stripped bytes_stripped_gzip
size none - - none
if [ "$1" = full ]; then AV="v2.22.0 v2.23.0 latest"; OV="v4.8.0 v4.9.0 v4.10.0 v4.12.0 v4.13.0 latest"; else AV=latest; OV=latest; fi
size anthropic-v1 $A latest anthropic-basic $A
for v in $AV; do size anthropic-v2 $A/v2 $v anthropic-basic $A; done
size openai-v3 $O/v3 latest openai-basic $O/v3
for v in $OV; do size openai-v4 $O/v4 $v openai-basic $O/v3; done
[ "$1" = full ] || exit 0

echo "== What a normal upgrade does"
up() { # sdk, module path, old version, program, newest major path
  local c; for c in "go get $2@upgrade" "go get $2@latest" "go get -u ./..." "go get -u all"; do
    new; prog "$4" "$2" "$2"; go get "$2@$3" >/dev/null 2>&1; go mod tidy >/dev/null 2>&1
    $c >g 2>&1; local x=$?
    row upgrade "$G" "$1" "$(go list -m -f '{{.Version}}' "$2")" "from $3: $c" "exit $x" "$(grep -c "$5" g go.mod | tr '\n' ' ')"
  done
  echo "-- go list -m -u $2"; go list -m -u "$2"; go list -m -u "$2" | grep -c . >/dev/null
  echo "-- asking for the new major on the old path"; go get "$2@$6" 2>&1 | tail -3 | tee g; row upgrade "$G" "$1" "$6" "go get old path@$6" "$(head -c 200 g | tr '\n\t' '  ')"; }
up anthropic $A v1.80.0 anthropic-basic $A/v2 "$(go list -m -f '{{.Version}}' $A/v2@latest)"
up openai $O/v3 v3.107.0 openai-basic $O/v4 "$(go list -m -f '{{.Version}}' $O/v4@latest)"

echo "== Only the import path changed: does it still compile?"
move() { # program, old path, new path
  new; prog "$1" "$2" "$2"; go get "$2@latest" >/dev/null 2>&1; go mod tidy >/dev/null 2>&1
  if go build -o b . >g 2>&1; then row move "$G" "$1" "$(go list -m -f '{{.Version}}' "$2")" "old path" compiles; else cat g; row move "$G" "$1" - "old path" "DOES NOT COMPILE"; fi
  new; prog "$1" "$2" "$3"; go get "$3@latest" >/dev/null 2>&1; go mod tidy >/dev/null 2>&1
  if go build -o b . >g 2>&1; then row move "$G" "$1" "$(go list -m -f '{{.Version}}' "$3")" "new path" compiles; else cat g; row move "$G" "$1" "$(go list -m -f '{{.Version}}' "$3")" "new path" "DOES NOT COMPILE"; fi; }
for p in anthropic-basic anthropic-stream-and-tool; do move $p $A $A/v2; done
for p in openai-basic openai-chat-stream openai-embeddings; do move $p $O/v3 $O/v4; done

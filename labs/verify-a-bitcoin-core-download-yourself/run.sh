#!/usr/bin/env bash
# Verify a real Bitcoin Core download the way bitcoincore.org describes, then try four fakes and record what each
# check says. Runs inside a throwaway Debian container (check.sh starts it). Nothing is installed or run.
#
# Cases:
#   1 real file, real SHA256SUMS, real signatures
#   2 the file with one byte changed
#   3 the changed file plus a SHA256SUMS edited to match it, with the real signature file
#   4 the same edited SHA256SUMS, signed by a new key nobody trusts ("fake" signer), key not imported
#   5 case 4 after also importing the fake key, as if it came from the same fake site
# Output: evidence dir (run.log, results.tsv, real-signers.tsv)
set -uo pipefail
VERSION=${VERSION:-31.1}
FILE=bitcoin-$VERSION-x86_64-linux-gnu.tar.gz
BASE=https://bitcoincore.org/bin/bitcoin-core-$VERSION
OUT=${OUT:-/lab/evidence/local}
mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
W=$(mktemp -d); cd "$W"
export GNUPGHOME="$W/gnupg-you"; mkdir -m 700 "$GNUPGHOME"

echo "== versions"
echo "   Bitcoin Core release: $VERSION | $(gpg --version | head -1) | $(sha256sum --version | head -1)"
echo "   started $(date -u +%FT%TZ)"

echo
echo "== DOWNLOAD from $BASE"
for f in "$FILE" SHA256SUMS SHA256SUMS.asc; do
  curl -fsSL -o "$f" "$BASE/$f" || { echo "CHECK FAILED: can't download $f"; exit 1; }
  echo "   $f: $(stat -c %s "$f") bytes"
done
echo "   lines in SHA256SUMS: $(wc -l < SHA256SUMS)"
echo "   signatures in SHA256SUMS.asc: $(grep -c 'BEGIN PGP SIGNATURE' SHA256SUMS.asc)"

echo
echo "== THE BUILDERS' KEYS: github.com/bitcoin-core/guix.sigs, folder builder-keys"
git clone -q --depth 1 https://github.com/bitcoin-core/guix.sigs guix.sigs || { echo "CHECK FAILED: can't clone guix.sigs"; exit 1; }
echo "   guix.sigs commit: $(git -C guix.sigs rev-parse --short HEAD) ($(git -C guix.sigs log -1 --format=%cs))"
echo "   key files: $(ls guix.sigs/builder-keys/*.gpg | wc -l)"
gpg --batch --quiet --import guix.sigs/builder-keys/*.gpg 2>/dev/null
echo "   keys imported: $(gpg --batch --list-keys --with-colons | grep -c '^pub')"

# hash_check <file> <sums>: what "sha256sum --check" says about this one file
hash_check() {
  local line
  line=$(grep " $FILE\$" "$2" | sed "s| $FILE\$| $1|")
  echo "$line" | sha256sum --check 2>&1 | head -1 | sed "s|^$1|$FILE|"
}
# sig_check <sums> <asc>: counts from gpg's machine-readable status lines
sig_check() {
  local st good bad nokey exp names
  st=$(gpg --batch --status-fd 1 --verify "$2" "$1" 2>/dev/null)
  good=$(echo "$st" | grep -c '^\[GNUPG:\] GOODSIG' || true)
  exp=$(echo "$st" | grep -c '^\[GNUPG:\] EXPKEYSIG' || true)
  bad=$(echo "$st" | grep -c '^\[GNUPG:\] BADSIG' || true)
  nokey=$(echo "$st" | grep -c '^\[GNUPG:\] NO_PUBKEY' || true)
  names=$(echo "$st" | grep -E '^\[GNUPG:\] (GOODSIG|EXPKEYSIG)' | cut -d' ' -f4- | sed 's/ <.*//' | paste -sd';')
  echo -e "$good\t$exp\t$bad\t$nokey\t$names"
}

printf 'case\twhat\tsha256sum_check\tgood_signatures\tgood_but_expired_key\tbad_signatures\tunknown_key_signatures\tgood_signers\n' > "$OUT/results.tsv"
record() {  # id, what, file, sums, asc
  local h s
  h=$(hash_check "$3" "$4"); s=$(sig_check "$4" "$5")
  IFS=$'\t' read -r g e b n names <<< "$s"
  echo
  echo "== CASE $1: $2"
  echo "   sha256sum --check: $h"
  echo "   gpg --verify: good $g | good but key expired $e | BAD $b | key not known $n"
  [ -n "$names" ] && echo "   good signatures from: $names"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$h" "$g" "$e" "$b" "$n" "$names" >> "$OUT/results.tsv"
}

# ---- case 1: the real thing ------------------------------------------------------------------------------------------
record 1 "real file, real SHA256SUMS, real signatures" "$FILE" SHA256SUMS SHA256SUMS.asc
gpg --batch --status-fd 1 --verify SHA256SUMS.asc SHA256SUMS 2>/dev/null \
  | awk '/^\[GNUPG:\] VALIDSIG/ {print $3}' > signer-fprs.txt
{ echo -e "fingerprint\tname_on_key"; while read -r fpr; do
    echo -e "$fpr\t$(gpg --batch --list-keys --with-colons "$fpr" | awk -F: '/^uid/ {print $10; exit}' | sed 's/ <.*//')"
  done < signer-fprs.txt; } > "$OUT/real-signers.tsv"
echo "   gpg's own words for the first signature:"
gpg --batch --verify SHA256SUMS.asc SHA256SUMS 2>&1 | sed -n '1,6p' | sed 's/^/     /'

# ---- case 2: one byte changed ----------------------------------------------------------------------------------------
cp "$FILE" changed.tar.gz
SIZE=$(stat -c %s changed.tar.gz); POS=$((SIZE / 2))
orig=$(dd if=changed.tar.gz bs=1 skip=$POS count=1 2>/dev/null | od -An -tu1 | tr -d ' ')
printf "\\$(printf '%03o' $(( (orig + 1) % 256 )))" | dd of=changed.tar.gz bs=1 seek=$POS conv=notrunc 2>/dev/null
echo
echo "   (changed byte $POS of $SIZE: $orig -> $(( (orig + 1) % 256 )); cmp says: $(cmp "$FILE" changed.tar.gz | head -1 | sed 's/.*differ: //'))"
record 2 "the file with one byte changed" changed.tar.gz SHA256SUMS SHA256SUMS.asc

# ---- case 3: changed file + SHA256SUMS edited to match ---------------------------------------------------------------
NEWHASH=$(sha256sum changed.tar.gz | cut -d' ' -f1)
sed "s|^[0-9a-f]\{64\}  $FILE\$|$NEWHASH  $FILE|" SHA256SUMS > SHA256SUMS.edited
echo
echo "   (SHA256SUMS.edited differs from SHA256SUMS in $(diff SHA256SUMS SHA256SUMS.edited | grep -c '^>') line)"
record 3 "changed file + SHA256SUMS edited to match + the real signature file" changed.tar.gz SHA256SUMS.edited SHA256SUMS.asc

# ---- case 4 and 5: the edited list signed by a key nobody trusts -----------------------------------------------------
FAKE="$W/gnupg-fake"; mkdir -m 700 "$FAKE"
GNUPGHOME="$FAKE" gpg --batch --quiet --passphrase '' --quick-gen-key "Bitcoin Core (release signing key) <release@bitcoincore.example>" ed25519 sign never 2>/dev/null
GNUPGHOME="$FAKE" gpg --batch --quiet --yes --armor --detach-sign --output SHA256SUMS.edited.asc SHA256SUMS.edited
FAKEFPR=$(GNUPGHOME="$FAKE" gpg --batch --list-keys --with-colons | awk -F: '/^fpr/ {print $10; exit}')
GNUPGHOME="$FAKE" gpg --batch --armor --export "$FAKEFPR" > fake-key.asc
echo
echo "   (fake key made in a separate keyring: \"Bitcoin Core (release signing key)\", fingerprint $FAKEFPR)"
record 4 "edited SHA256SUMS signed by a new fake key, not imported" changed.tar.gz SHA256SUMS.edited SHA256SUMS.edited.asc
gpg --batch --quiet --import fake-key.asc 2>/dev/null
record 5 "same, after importing the fake key from the same fake site" changed.tar.gz SHA256SUMS.edited SHA256SUMS.edited.asc
in_guix=$(grep -rl "$FAKEFPR" guix.sigs/builder-keys 2>/dev/null | wc -l)
echo "   is $FAKEFPR in guix.sigs/builder-keys? files containing it: $in_guix"
real_in_guix=0
while read -r fpr; do
  for k in guix.sigs/builder-keys/*.gpg; do
    gpg --batch --with-colons --import-options show-only --import "$k" 2>/dev/null | grep -q "fpr:::::::::$fpr:" && { real_in_guix=$((real_in_guix + 1)); break; }
  done
done < signer-fprs.txt
echo "   case 1 signing keys found in guix.sigs/builder-keys: $real_in_guix of $(wc -l < signer-fprs.txt)"
echo -e "fake_key_in_guix_sigs\t$in_guix\nreal_signing_keys_in_guix_sigs\t$real_in_guix of $(wc -l < signer-fprs.txt)" > "$OUT/key-check.tsv"

# ---- the verdict, per case ---------------------------------------------------------------------------------------------
echo
echo "== SUMMARY"
python3 - "$OUT/results.tsv" <<'PY'
import csv, sys
rows = list(csv.DictReader(open(sys.argv[1]), delimiter="\t"))
fail = lambda m: (print(f"CHECK FAILED: {m}"), sys.exit(1))
for r in rows:
    print(f"   case {r['case']}: hash {r['sha256sum_check'].split(': ')[-1]:<6} | good sigs {r['good_signatures']:>2} | bad {r['bad_signatures']:>2} | unknown key {r['unknown_key_signatures']:>2} | {r['what']}")
c = {r["case"]: r for r in rows}
c["1"]["sha256sum_check"].endswith("OK") and int(c["1"]["good_signatures"]) + int(c["1"]["good_but_expired_key"]) >= 5 or fail("the real release didn't verify")
c["2"]["sha256sum_check"].endswith("FAILED") or fail("a changed byte passed the hash check")
c["3"]["sha256sum_check"].endswith("OK") and int(c["3"]["good_signatures"]) == 0 and int(c["3"]["bad_signatures"]) > 0 or fail("case 3 should pass the hash and fail every signature")
int(c["4"]["good_signatures"]) == 0 and int(c["4"]["unknown_key_signatures"]) == 1 or fail("case 4 should be one unknown-key signature")
int(c["5"]["good_signatures"]) == 1 or fail("case 5 should be one good signature from the fake key")
print("   CHECK PASSED")
PY
rc=$?
echo
echo "== done $(date -u +%FT%TZ)"
exit $rc

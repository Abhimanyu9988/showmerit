# The node steps of reproduce.sh, for one node. Sourced by reproduce.sh, never run alone. Every hx wait is capped by the
# script's clock (cap ... 120 keeps 120 s for the results), so a slow mirror can't run past the runner's 14 minutes.
node_before() {   # node label, node name. Everything for one node into node-<label>.txt; never calls fail (runs in the background)
  local l=$1 n=$2 pkg run adv
  {
    echo "--- $l ($n)"
    run=$(hx "$n" 20 uname -r)
    pkg=$(hx "$n" 20 rpm -qf "/boot/vmlinuz-$run" --qf '%{NAME}\n' | head -1)
    adv=$(advisory_of "$pkg")
    echo "uname -r: $run (package $pkg, its fix: $(fixed_of "$pkg"), advisory $adv)"
    echo "system-release: $(hx "$n" 20 rpm -q system-release); /etc/dnf/vars/releasever: $(hx "$n" 20 cat /etc/dnf/vars/releasever 2>/dev/null || echo none)"
    echo "\$ dnf check-release-update"
    hx "$n" "$(cap 90 120)" dnf check-release-update 2>&1 | grep -vE '^\s*$' | head -4 | cut -c1-160 | sed 's/^/  /'
    echo "rpm -q $pkg: $(hx "$n" 20 rpm -q "$pkg" | tr '\n' ' ')"
    echo "dnf versionlock list (kernel lines):"
    hx "$n" "$(cap 90 120)" dnf -q versionlock list 2>&1 | grep -E '^kernel' | sed 's/^/  /'
    echo "STATE pkg=$pkg run=$run adv=$adv locked=$(hx "$n" "$(cap 90 120)" dnf -q versionlock list 2>/dev/null | grep -c "^$pkg-[0-9]")"
    echo "[locked, own version] \$ dnf -y upgrade $pkg"
    hx "$n" "$(cap 240 120)" dnf -y upgrade "$pkg" 2>&1 | grep -E "^ *($pkg |Install|Upgrad|Complete|Nothing|No |Error)" | tail -5 | cut -c1-200
    echo "STATE plain=$(newest_installed "$n" "$pkg")"
    echo "[locked, $ADVISORY_REL] \$ dnf -y update --advisory $adv --releasever $ADVISORY_REL"
    hx "$n" "$(cap 240 120)" dnf -y update --advisory "$adv" --releasever "$ADVISORY_REL" 2>&1 | grep -E "^ *($pkg |Install|Upgrad|Complete|Nothing|No |Error)" | tail -5 | cut -c1-200
    echo "STATE advisory=$(newest_installed "$n" "$pkg")"
    echo "\$ dnf versionlock delete '$pkg*'"
    hx "$n" "$(cap 90 120)" dnf -q versionlock delete "$pkg*" 2>&1 | tail -3 | cut -c1-200
    echo "$pkg lines left in dnf versionlock list: $(hx "$n" "$(cap 90 120)" dnf -q versionlock list 2>/dev/null | grep -c "^$pkg")"
    echo "[unlocked, own version] \$ dnf -y upgrade $pkg"
    hx "$n" "$(cap 300 120)" dnf -y upgrade "$pkg" 2>&1 | grep -E "^ *($pkg |Install|Upgrad|Complete|Nothing|No |Error)" | tail -5 | cut -c1-200
    echo "STATE unlocked_plain=$(newest_installed "$n" "$pkg")"
    echo "[unlocked, $ADVISORY_REL] \$ dnf -y update --advisory $adv --releasever $ADVISORY_REL"
    hx "$n" "$(cap 300 120)" dnf -y update --advisory "$adv" --releasever "$ADVISORY_REL" 2>&1 | grep -E "^ *($pkg |Install|Upgrad|Complete|Nothing|No |Error)" | tail -5 | cut -c1-200
    echo "STATE unlocked_advisory=$(newest_installed "$n" "$pkg")"
    echo "grubby --default-kernel: $(hx "$n" 20 grubby --default-kernel 2>&1 | head -1)"
    echo "rpm -q $pkg now: $(hx "$n" 20 rpm -q "$pkg" | tr '\n' ' ')"
  } > "node-$l.txt" 2>&1
}
state() { sed -n "s/^STATE .*\b$2=\([^ ]*\).*/\1/p" "node-$1.txt" | tail -1; }   # node label, field

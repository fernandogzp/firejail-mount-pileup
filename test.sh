#!/bin/bash
# Tests for firejail-mount-heal. Logic only, with fakes: no root, no mounts, no firejail. The real race is in repro.sh.
# Run: bash test.sh
# shellcheck disable=SC2016,SC2034,SC2086  # the checks are evaluated later, on purpose
HEAL="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/firejail-mount-heal"
T=$(mktemp -d); ok=0; bad=0
check() { if eval "$2"; then echo "PASS $1"; ok=$((ok+1)); else echo "FAIL $1"; bad=$((bad+1)); fi; }
line() { echo "$1 33 0:29 /firejail/firejail.ro.dir /run/firejail/firejail.ro.dir ro,nosuid shared:5 - tmpfs tmpfs rw"; }
fake() { : > "$T/mi"; for i in $(seq "$1"); do line "$i" >> "$T/mi"; done; echo "77 33 0:29 / /run/other rw - tmpfs tmpfs rw" >> "$T/mi"; }
cat > "$T/umount" <<EOF
#!/bin/bash
echo "umount \$*" >> "$T/calls"; [ -e "$T/umount-fails" ] || { grep -v ' /run/firejail/firejail.ro.dir ' "$T/mi" > "$T/mi.n"; mv "$T/mi.n" "$T/mi"; }
EOF
cat > "$T/plant" <<EOF
#!/bin/bash
echo "plant" >> "$T/calls"; [ -e "$T/umount-fails" ] || echo "1 33 0:29 /firejail/firejail.ro.dir /run/firejail/firejail.ro.dir ro - tmpfs tmpfs rw" >> "$T/mi"
EOF
cat > "$T/alert" <<EOF
#!/bin/bash
echo "\$1 \$2 \$3" >> "$T/alerts"
EOF
chmod +x "$T/umount" "$T/plant" "$T/alert"
run() { : > "$T/calls"; : > "$T/alerts"; FJH_MOUNTINFO="$T/mi" FJH_UMOUNT="$T/umount" FJH_PLANT="$T/plant" FJH_ALERT="$T/alert" "$HEAL" > "$T/out" 2>&1; echo $? > "$T/rc"; }

fake 1;  run; check "1 mount: no action, no alert, exit 0"        '[ "$(cat $T/rc)" = 0 ] && [ ! -s $T/calls ] && [ ! -s $T/alerts ]'
fake 0;  run; check "0 mounts: no action"                           '[ "$(cat $T/rc)" = 0 ] && [ ! -s $T/calls ]'
fake 50; run; check "50 mounts (= limit): left alone"               '[ "$(cat $T/rc)" = 0 ] && [ ! -s $T/calls ] && [ ! -s $T/alerts ]'
fake 51; run; check "51 mounts: unmount, THEN plant, in that order" '[ "$(sed -n 1p $T/calls | cut -d" " -f1)" = umount ] && [ "$(sed -n 2p $T/calls)" = plant ]'
              check "51 mounts: unmount targets the ro.dir"         'grep -q "^umount /run/firejail/firejail.ro.dir$" $T/calls'
              check "51 mounts: ends at 1, warn alert, exit 0"      '[ "$(cat $T/rc)" = 0 ] && grep -q "^warn firejail-mounts .*51 stacked.* 1 in" $T/alerts'
              check "the unrelated mount line survives"             'grep -q " /run/other " $T/mi'
fake 9000; touch "$T/umount-fails"; run
              check "unmount fails: crit alert and exit 1"          '[ "$(cat $T/rc)" = 1 ] && grep -q "^crit firejail-mounts .*NOT healed: 9000" $T/alerts'
rm -f "$T/umount-fails"

fake 51; : > "$T/calls"; : > "$T/alerts"
FJH_MOUNTINFO="$T/mi" FJH_UMOUNT="$T/umount" FJH_PLANT="$T/plant" "$HEAL" > "$T/out" 2>&1; echo $? > "$T/rc"
              check "no alert command set: it still heals and exits 0"  '[ "$(cat $T/rc)" = 0 ] && grep -q "healed: 51 stacked" $T/out && [ ! -s $T/alerts ]'
echo "$ok passed, $bad failed"; [ "$bad" = 0 ]

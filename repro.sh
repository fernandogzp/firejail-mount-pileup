#!/bin/bash
# Reproducer for the /run/firejail mount pile-up in firejail 0.9.72 (fixed upstream by PR #6307, first released in 0.9.74).
# It works inside a PRIVATE mount namespace, so the host's mount table is never touched.
#
#   sudo unshare -m --propagation private bash repro.sh <user> [parallel starts, default 20] [rounds, default 3]
#
# Each round: remove every mount of the directory, start N sandboxes at the same moment, count the mounts.
# With the fix the count is 1. Without it, it is usually more.
set -u
user=${1:?usage: repro.sh <user> [N] [rounds]}; N=${2:-20}; rounds=${3:-3}
D=/run/firejail/firejail.ro.dir
count() { grep -c " $D " /proc/self/mountinfo; }
home=$(getent passwd "$user" | cut -d: -f6)
gate=$(mktemp -u); mkfifo "$gate"
# every sandbox waits at a gate (a FIFO) and they are all released at the same moment
wave() {
  for _ in $(seq "$N"); do
    ( read -r _ < "$gate"; exec setpriv --reuid "$user" --regid "$user" --init-groups env HOME="$home" \
        timeout 30 firejail --quiet --noprofile --net=none /bin/true ) &
  done
  sleep 1; : > "$gate"; wait
}
jail() { setpriv --reuid "$user" --regid "$user" --init-groups env HOME="$home" timeout 30 firejail --quiet --noprofile --net=none /bin/true; }
mount --make-shared /run                       # /run is a shared mount on a normal host; keep it so in here
firejail --version | head -n 1
for r in $(seq "$rounds"); do
  umount -R "$D" 2>/dev/null
  wave
  echo "round $r: $N parallel starts from zero mounts -> $(count) mounts of $D"
done
echo "now one mount is left in place and $N more sandboxes start together:"
umount -R "$D" 2>/dev/null; jail
wave
echo "with one mount already there -> $(count) mounts"
rm -f "$gate"

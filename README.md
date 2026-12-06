# firejail-mount-pileup

A reproducer and a workaround for a race in firejail 0.9.72 that stacks mounts on
`/run/firejail/firejail.ro.dir` and makes every sandbox start slow.

**I did not find this bug.** It was fixed upstream in April 2024: commit `e53b6d66b`, pull request
[netblue30/firejail#6307](https://github.com/netblue30/firejail/pull/6307), first released in firejail
0.9.74. This repository exists because Ubuntu 24.04 still ships 0.9.72, and the bug cost me 13 hours of
downtime before I knew what it was.

## Do you have it?

```
firejail --version | head -n 1
grep -c ' /run/firejail/firejail.ro.dir ' /proc/self/mountinfo
```

A firejail older than 0.9.74 and a count far above 1 means you have it. On my server the count was 10,835
after one boot, and each firejail start took more than 30 seconds.

## What happens

firejail 0.9.72 makes that directory read-only by bind-mounting it on itself, in the host's mount
namespace. It skips the step when the directory already looks read-only. `/run` is a shared mount. When
several sandboxes start at the same moment and the mount is not there yet, each of them mounts, and the
mounts stack. Every later start reads the mount table several times, so every start gets slower for every
sandbox on the machine.

Once a single mount is in place, parallel starts leave the count at 1. So the damage is done at boot, when
many sandboxes start together from nothing, and it stays until the mounts are removed or the machine
reboots.

Upstream now does this setup while holding a lock. The function that mounts is the same in 0.9.72 and in
current upstream; the lock around it is the change.

## Reproduce it

`repro.sh` works inside a private mount namespace, so your host's mount table is not touched. Each round
removes every mount of the directory, releases N sandboxes at the same instant, and counts.

```
sudo unshare -m --propagation private bash repro.sh <user> 60 5
```

The race is intermittent. This is a real run on a busy 4-core arm64 server, Ubuntu 24.04,
firejail 0.9.72-2ubuntu3. One round of five stacked mounts:

```
firejail version 0.9.72
round 1: 60 parallel starts from zero mounts -> 1 mounts of /run/firejail/firejail.ro.dir
round 2: 60 parallel starts from zero mounts -> 3 mounts of /run/firejail/firejail.ro.dir
round 3: 60 parallel starts from zero mounts -> 1 mounts of /run/firejail/firejail.ro.dir
round 4: 60 parallel starts from zero mounts -> 1 mounts of /run/firejail/firejail.ro.dir
round 5: 60 parallel starts from zero mounts -> 1 mounts of /run/firejail/firejail.ro.dir
now one mount is left in place and 60 more sandboxes start together:
with one mount already there -> 1 mounts
```

An earlier version of the script started the sandboxes in a plain loop instead of releasing them together.
It did not reproduce in seven rounds. These are four of them:

```
firejail version 0.9.72
round 1: 40 parallel starts from zero mounts -> 1 mounts of /run/firejail/firejail.ro.dir
round 2: 40 parallel starts from zero mounts -> 1 mounts of /run/firejail/firejail.ro.dir
round 3: 40 parallel starts from zero mounts -> 1 mounts of /run/firejail/firejail.ro.dir
round 4: 40 parallel starts from zero mounts -> 1 mounts of /run/firejail/firejail.ro.dir
now one mount is left in place and 40 more sandboxes start together:
with one mount already there -> 1 mounts
```

I have not run it against a fixed firejail. With the fix every round should give 1.

## Workaround

**Prevent it.** Start one sandbox alone at boot, before anything starts many together.
[`systemd/firejail-ro-plant.service`](systemd/firejail-ro-plant.service) is a unit that does that. Set its
user and add your own units to `Before=`.

**Recover.** This is safe for running sandboxes, because each has its own mount namespace:

```
sudo umount -R /run/firejail/firejail.ro.dir
```

On my server that took 80 seconds for 10,835 mounts, and a firejail start went back to 0.06 seconds.

**Do both on a timer.** `firejail-mount-heal` counts the mounts and does nothing while there are 50 or fewer.
Above that it unmounts them all and starts one sandbox to leave the single mount. Set `FJH_ALERT` to a
command if you want to be told; it is called as `<command> <warn|crit> firejail-mounts <message>`.

The real fix is a firejail with PR #6307. Use these only until your distribution has it.

## Tests

The same lint and tests run on GitHub on every push: see [`.github/workflows/ci.yml`](.github/workflows/ci.yml).

`bash test.sh` checks the logic of `firejail-mount-heal` with fake commands: no root, no mounts, no firejail.
This is its real output:

```
PASS 1 mount: no action, no alert, exit 0
PASS 0 mounts: no action
PASS 50 mounts (= limit): left alone
PASS 51 mounts: unmount, THEN plant, in that order
PASS 51 mounts: unmount targets the ro.dir
PASS 51 mounts: ends at 1, warn alert, exit 0
PASS the unrelated mount line survives
PASS unmount fails: crit alert and exit 1
PASS no alert command set: it still heals and exits 0
9 passed, 0 failed
```

## Limits

- The numbers from my server (10,835 mounts, 30 seconds, 80 seconds, 0.06 seconds) are from its operations
  log of 1 and 2 December 2026. They are not from a run of this repository.
- `firejail-mount-heal` in this form was tested only with fakes. An earlier copy of it runs on my server.
- The unit file here is an example I adapted. The one on my server names my own services.
- I checked Ubuntu 24.04 on arm64 only. Other distributions that ship 0.9.72 probably behave the same;
  I have not tried them.

## Licence

MIT. See [LICENSE](LICENSE).

Fernando Gutiérrez Pardo

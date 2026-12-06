# Notes for coding agents

A reproducer and a workaround for the firejail 0.9.72 mount pile-up.

## Layout

- `repro.sh`: the race, inside a private mount namespace (needs root; not run in CI)
- `firejail-mount-heal`: the repair script
- `test.sh`: its logic, with fakes
- `README.md`: every command block in it is the real output of a real run.
- `.github/workflows/ci.yml`: runs the lint and the tests below on every push.

## Check your work

Run these before you say a change is done. CI runs the same commands.

```
shellcheck -S warning firejail-mount-heal repro.sh test.sh
bash test.sh
```

## Rules

- Keep it small: no new dependencies, no new files unless the change needs them.
- A change in behaviour needs a test that fails without it.
- Never write an output into the README by hand. Run the command and paste what it printed. If a number in the
  README changes, run it again.
- Say what you did not test.
- Do not change `LICENSE`.

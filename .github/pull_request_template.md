## What and why

Closes #

## Checklist

- [ ] Within scope: not an EQ/plugin/virtual-driver/routing-bus/telemetry/network/auto-updater feature (see `docs/SPEC.md` non-goals)
- [ ] `cd app && ./scripts/verify.sh` passes
- [ ] Tested by hand if audio/tap/device code changed (macOS version, output device, apps):
- [ ] IOProc / `CTaperDSP` changes: no allocation, locks, or ObjC/Swift runtime calls; atomics only
- [ ] Tap teardown order preserved (stop, destroy IOProc, destroy aggregate, destroy tap)
- [ ] No new dependencies, no network code
- [ ] README/docs updated if behavior changed

## AI assistance

- [ ] No AI tools used
- [ ] AI tools used (tool and which parts):

I have read and understand every line of this change.

# Host profile: <hostname>

Local only, at `context-private/host.md`; one per machine. Facts, not guesses: mark anything not yet proven on this host as unproven.

## Devices

Each phone attached here: agistry resource name, model, serial, chip/GPU, which backends it can run, and its per-device rules (whose phone it is, what may be replaced, volume and quiet hours).

## Toolchains

What this machine can build (Android, iOS) and any local-only build recipe it needs.

## iOS path

Where iOS builds come from (built here, or from `ios-lab:router`), and how to install, launch, screenshot, read logs and crash logs on an iPhone from here.

## Tool locations

Paths of host tools that are not on `PATH` or need a specific environment.

## Local services

Services agents use on or from this machine (LLM servers e2e uses, registries), with addresses and use limits.

## Notes

Anything else a session on this machine must know before device, build or iOS work.

---
name: upstream-nos3-merge
description: Checklist for merging a nasa/nos3 release into this fork or bumping NOS3_GIT_COMMIT - the external pins that must move with it (42, nos3-64 image, cryptolib standalone) and why local cfg/ matters at runtime.
---

# Merging upstream nasa/nos3

## Why the local checkout matters at runtime

The FSW image builds `nasa/nos3` from GitHub at `NOS3_GIT_COMMIT`, but `task docker:up` runs
`nos3:config` on **this** checkout's `cfg/` and the containers bind-mount the generated files:
`cfg/build/sims/nos3-simulator.xml` (all sims), `cfg/build/InOut/` and `Inp_*.txt` (42),
`nos_engine_server_config.json`. So binaries come from the image, config from the local checkout.
Keep both on the same release, or features silently mismatch.

History: before 2026-11-24 the branch was based on 1.7.4 (`4428de56`) while the image built
`v1_07_06`. Merging `nasa/nos3` main (`1dadc685` = `v1_07_06`) as `728a17ca` aligned them and
exposed the external pins below that had not moved. The merge was clean: vs upstream the branch
differs only in `deployments/` plus one `.gitignore` line.

## Checklist when moving to a new release

1. `scripts/cfg/prepare.sh` - the 42 ref upstream clones (`-b dev_20260403` at `v1_07_06`,
   set by `nasa/nos3@46a6ce11`, issue #846). Mirror it in `FORTYTWO_GIT_COMMIT` (`scripts/env.sh`)
   and the `services/fortytwo/Containerfile` `GIT_COMMIT` default.
2. `ivvitc/nos3-64` tag in upstream `scripts/env.sh` (`DBOX`) and `.github/workflows/build.yml`
   (`20261021` at `v1_07_06`). Set `NOS3_IMAGE_URI` in `scripts/env.sh` to match (compose passes it),
   and the `ARG IMAGE_URI` default in `services/nos3-base/Containerfile` (used only by plain docker builds).
3. `components/cryptolib/support/standalone/standalone.{c,h}` - on the 1.7.6 branch upstream's file is
   built unmodified (the local override and its `COPY` lines in `services/nos3-base/Containerfile` were removed;
   2026-12-04, see git history). Its prompt spam / CPU spin is avoided by `stdin_open: true` on
   the `nos3-cryptolib` compose service (stdin stays open, so `fgets` blocks). On a bump, just confirm upstream's main loop still
   reads stdin and the TCP retry is still there (see `radio-cryptolib-link`).
4. New config features in `cfg/sims/nos3-simulator.xml` and `cfg/InOut/` that need newer external
   components (e.g. `GENERIC_RADIO_42_PROVIDER` needs a CommLink-capable 42).
5. Pin to the release tag (`v1_07_06`), not `main`/`dev`. At 2026-12 `main`, `dev` and `v1_07_06`
   had identical trees, but branches move.
6. After `task docker:up`, `cfg/nos3-mission.xml` is rewritten (start-time, gsw, fsw, and sc-1-cfg
   from `NOS3_SC_CFG_FILE` in `scripts/env.sh`); don't commit it (`git restore cfg/nos3-mission.xml`).
   On a bump, check that upstream's default `<sc-1-cfg>` still matches the default in `env.sh`.
   See `docs/FlowDiagram.md` "Configuration Flow".

---
name: fortytwo-vnc-image
description: The 42 (fortytwo) image - noVNC remote-resize default, Dockerfile layer ordering so the 42 ref change doesn't re-download Julia, why Julia is required, and expected build times.
---

# 42 / VNC image (`services/fortytwo/Dockerfile`)

## noVNC defaults

The image installs Ubuntu's noVNC 1.0.0, which has no `defaults.json`. "Scaling Mode: Remote
Resizing" is made the default by patching `/usr/share/novnc/app/ui.js`
(`UI.initSetting('resize', 'off')` -> `'remote'`) in the `x-vnc` stage; a `grep -q` fails the build
if the patch stops applying. `index.html` is linked to `vnc.html`.
Precedence: `?resize=` URL param > browser-saved setting > this default. If a browser still shows
the old mode, clear site data. Ad hoc: `http://localhost:30090/vnc.html?resize=remote`.
TurboVNC supports remote resize.

## Layer ordering and Julia

- 42's `Makefile` runs `julia` (`MetaCode/*.jl`) to regenerate auto-generated sources when headers
  are newer, so Julia stays installed (`curl -fsSL https://install.julialang.org | sh -s -- --yes`).
- Julia downloads ~300 MB from `julialang-s3.julialang.org`; measured 0.5-0.8 MB/s from this host,
  so the step took ~11 min (2026-12-03) and 20+ min on a slower run. Slow, not hung; watch with
  `docker buildx history ls` / `docker buildx history logs --follow <ref>`.
- `ARG/ENV GIT_URL GIT_COMMIT` used to sit at the top of the `fortytwo` stage, so changing the 42 ref
  invalidated the octave and Julia layers. They now sit just before the clone, so a ref change only
  re-runs clone + `make`. (The first build after that move still re-runs Julia once.)

## Clone size

`git clone --depth 1 --shallow-submodules` is used (as upstream `prepare.sh` does), but it saves
little: one commit of `nasa-itc/42` is ~863 MB of files (`World/` 437 MB, e.g. `BlueMarbleNG.ppm`
101 MB; `Model/` 402 MB, JPL `ascp*.430/440` ephemerides), ~330 MB compressed; 42 has no submodules.
From inside the Docker VM a single GitHub stream ran at ~127 KiB/s (2026-12-04), ~8x slower than
the macOS host, so the clone step took 15-20+ min. Ideas not yet done: split clone and `make` into
separate `RUN`s so the clone layer is cached per ref; push a prebuilt image per 42 ref.
Shallow clone caveat: the entrypoint's `RECOMPILE=true` path (`git fetch && git checkout`) cannot
switch to another ref; use `git fetch --depth 1 origin <ref> && git checkout FETCH_HEAD`.

## 42 ref must match the cfg/InOut release

| Branch cfg | 42 ref | Result |
|---|---|---|
| 1.7.4 (`nos3#772-docker-compose-works`) | `dev_20260403` (`eda252b`) | sim clock hung after ~100 s, and after ~16.5 min on a rerun (see `radio-cryptolib-link`) |
| 1.7.4 | `nos3-main` (`4ab8422`, 2025-07-08) | 36.5 min, no stall (A/B test 2026-12-04) - **current pin on this branch** |
| 1.7.6 (`v1_07_06`) | `dev_20260403` | what upstream pairs (`prepare.sh`, CommLink for `GENERIC_RADIO_42_PROVIDER`, #846); not yet tested here |

`dev_20260403` is a tag on the same commit as branch `nos3-dev`. One clean B run vs two A stalls is
strong but not conclusive; another run of either would firm it up.

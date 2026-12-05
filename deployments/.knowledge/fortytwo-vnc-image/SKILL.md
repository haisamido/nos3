---
name: fortytwo-vnc-image
description: The 42 (fortytwo) image - noVNC remote-resize default, Containerfile layer ordering so the 42 ref change doesn't re-download Julia, why Julia is required, and expected build times.
---

# 42 / VNC image (`services/fortytwo/Containerfile`)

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

## 42 ref per branch, and the sim clock hang

| Branch / cfg | 42 ref | cryptolib | Result |
|---|---|---|---|
| `-1.7.4-works` (1.7.4 cfg) | `dev_20260403` (`eda252b`) | local override (busy loop, ~100% CPU) | clock hung after ~100 s, ~16.5 min |
| `-1.7.4-works` (1.7.4 cfg) | `nos3-main` (`4ab8422`, 2025-07-08) | local override (busy loop) | 36.5 min clean - **pin on `-1.7.4-works`** |
| `-1.7.6-works` (1.7.6 cfg) | `dev_20260403` | local override (busy loop) | clock hung after ~2 min 11 s |
| `-1.7.6-works` (1.7.6 cfg) | `dev_20260403` | **upstream, blocking stdin (~0% CPU)** | **~30 min clean** (2026-12-04), then clean restarts - **pin on `-1.7.6-works`** |
| `-1.7.6-works` (1.7.6 cfg) | `dev_20260403` | upstream (~1.6% CPU) | clock hung within seconds of startup (2026-12-05; run had an unused `LOCAL_BUILD` line in `.env`, since reverted; next run clean) |

The hang is intermittent and its cause is not established. Removing the cryptolib spin was followed by
clean runs, but one hang has since occurred without the spin (see `radio-cryptolib-link` failure mode 4,
which also notes a late-starting `thruster-sim` as a candidate startup trigger). The new 42 adds
`CommLinkPerformance()` per step and changed `42gl.c`; any link to the hang is inferred, not measured.
`dev_20260403` is what upstream `v1_07_06` pairs (`prepare.sh`, CommLink for `GENERIC_RADIO_42_PROVIDER`,
#846); it is a tag on the same commit as branch `nos3-dev`. With graphics on, 42 runs `SimStep()` from
the GLUT idle callback (`42exec.c` `HandoffToGui`), so a graphics stall would also stop ticks; the
graphics-off test (`Graphics Front End? FALSE` in `cfg/InOut/Inp_Sim.txt`) was not needed in the end.

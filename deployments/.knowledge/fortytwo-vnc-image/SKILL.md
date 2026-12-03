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

## 42 ref

`FORTYTWO_GIT_COMMIT=dev_20260403` (tag, same commit as `nos3-dev`, `eda252b`) to match
`nasa/nos3` `v1_07_06` and provide CommLink for the radio sim (see `radio-cryptolib-link`).
Verified running against both 1.7.4 and 1.7.6-era configs without breaking telemetry on 1.7.4.

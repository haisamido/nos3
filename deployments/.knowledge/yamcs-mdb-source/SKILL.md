---
name: yamcs-mdb-source
description: Where YAMCS gets its command/telemetry definitions (XTCE) in this deployment - COMPONENT_DIR, filled from nasa/nos3 components at NOS3_GIT_COMMIT by the yamcs Containerfile's own components stage (before: the FSW image nos3-base:dev, and earlier the frozen ghcr nos3-base:dev) - the generic_radio HK mismatch the old base caused, and how it was aligned with the FSW release.
---

# YAMCS MDB source

`yamcs.nos3.yaml` (from the `nasa-itc/nos3_yamcs_master` clone) loads each component's XTCE from
`${env.COMPONENT_DIR}/<component>/gsw/<component>.xtce`. In the `nos3-gsw` container
`COMPONENT_DIR=/home/nos3/builds/nos3/components`.

- **Since 2026-12-07:** YAMCS builds on its own `ubuntu:22.04` base stage in both `NOS3_MODE`s. Its
  `components` stage (ubuntu + git) clones `nasa/nos3` at `NOS3_GIT_COMMIT` (`v1_07_06`) with only
  the `components/` submodules, and `base` copies each `components/*/gsw/` to `COMPONENT_DIR`, so
  the XTCE still matches the FSW release (same 15 `.xtce` files as `nos3-base:dev`). It no longer
  needs `nos3-base:dev`; `task docker:build` builds all four images in one `compose build --pull`.
  To check: `docker exec nos3-m01-sc01-gsw ls $COMPONENT_DIR/*/gsw`.
- **2026-12-05 to 2026-12-07:** YAMCS was built `FROM nos3-base:dev` (`IMAGE_URI=${NOS3_IMAGE_LATEST}`), the
  FSW image built from `nasa/nos3` at `NOS3_GIT_COMMIT` (`v1_07_06`), so the XTCE matches the FSW
  release. `task docker:build` built `nos3-fsw` first, then `nos3-gsw` without `--pull`.
- **Before:** the base was `ghcr.io/haisamido/nos3-base:dev`, whose tree is `nasa/nos3` dev as of
  2025-08-08 (`9e69addf`); the comparison below is for that old base. See `image-provenance-and-pinning`.

## Comparison (2026-12, baked vs `v1_07_06`)

14 of 15 XTCE files are identical (including `generic_adcs`, so `GENERIC_ADCS_SET_MODE_CC` is fine).
`generic_radio.xtce` differs: the baked copy has an extra `DEVICE_COUNT` entry after
`DEVICE_ERR_COUNT` in `GENERIC_RADIO_HK_TLM`. FSW 1.7.6 no longer sends it, so `FORWARD_ERR_COUNT`,
`FORWARD_COUNT`, `DEVICE_COUNTER`, `DEVICE_CONFIG`, `PROXIMITY_SIGNAL` decode shifted.
This does not affect the `radio-in` link count. SpaceCOP (new in 1.7.6) ships COSMOS definitions
only, no XTCE.

Re-run the comparison:
```bash
for f in $(docker exec nos3-m01-sc01-gsw sh -c 'grep -o "COMPONENT_DIR}/[a-z0-9_]*/gsw/[a-z0-9_]*\.xtce" /home/nos3/.nos3/src/main/yamcs/etc/yamcs.nos3.yaml' | sed 's|COMPONENT_DIR}/||'); do
  diff -q <(docker exec nos3-m01-sc01-gsw cat /home/nos3/builds/nos3/components/$f) ../components/$f >/dev/null && echo "same    $f" || echo "DIFFERS $f"; done
```

## Options to align (option 4 implemented 2026-12-05)

1. Bind-mount the checkout's `components/` read-only at `/home/nos3/builds/nos3/components` in
   `nos3-gsw` (recommended: always matches the merged release, no rebuild).
2. Clone `nasa/nos3` at `NOS3_GIT_COMMIT` in `services/yamcs/Containerfile` and point `COMPONENT_DIR` at it.
   **Implemented 2026-12-07** (only the `components/` submodules, `gsw/` copied to `COMPONENT_DIR`).
3. Rebuild `nos3-base` on the release and stop using `:dev`.
4. Build YAMCS FROM the NOS3 image (`nos3-base`), which already has the release's `components/` -
   implemented 2026-12-05, replaced by option 2 on 2026-12-07 (yamcs image 16 GB -> 1.8 GB dev,
   0.5 GB deployment; ROADMAP 1.5 done).

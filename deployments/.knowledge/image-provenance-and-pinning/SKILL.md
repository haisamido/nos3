---
name: image-provenance-and-pinning
description: Where each deployment image and cloned source comes from, which refs move upstream (branches, :dev tags), how that caused breakages, and how to pin. Includes how ghcr.io/haisamido/nos3-base:dev is built, and why every component is compiled but only the sc-1-cfg apps load (FSW startup-script mount).
---

# Image provenance and pinning

The diagram in `deployments/README.md` ("Image provenance") is the visual version of this page.
Values come from `scripts/env.sh`, which override Containerfile `ARG` defaults via `compose.yaml`.

## Built images

| Image | FROM | Source cloned at build | Runs |
|---|---|---|---|
| `nos3-base-fortytwo:dev` | `ghcr.io/haisamido/nos3-base:dev` (`x-vnc` stage) | `nasa-itc/42` @ `FORTYTWO_GIT_COMMIT` | `nos3-fortytwo` |
| `nos3-base-yamcs:dev` | `nos3-base:dev` (the NOS3 image, via `IMAGE_URI=${NOS3_IMAGE_LATEST}`; built after it) | `nasa-itc/nos3_yamcs_master` @ `nos3-dev` (moving; `v1_07_06` pins submodule `gsw/yamcs` at `7be4485`, branch tip was `dab4450` on 2026-12-04) | `nos3-gsw` |
| `nos3-base:dev` (built from `services/nos3-base/`; was `nos3-base-local:dev`) | `docker.io/ivvitc/nos3-64:20261021` (1.7.6 branch; `20251107` on the 1.7.4 branches) | `nasa/nos3` @ `NOS3_GIT_COMMIT` (`v1_07_06`) | `nos3-fsw` + 23 sim/engine services |
| `nos3-base-openmct:dev` | `docker.io/library/ubuntu:25.04` | `akhenry/openmct-yamcs` @ `master` + `nasa/openmct` @ `master` (both moving) | `nos3-openmct` |

The `nos3-base:dev` image has no baked-in entrypoint (`CMD ["bash"]`); each service sets its own
command. `nos3-fsw` runs upstream's `scripts/fsw/fsw_respawn.sh` (restarts `core-cpu1 -R PO` if it
dies) with `working_dir` = FSW_DIR, after creating `data/{cam,evs,hk,inst}` and a 1 MB
`data/dummy.txt` (upstream's `fsw_cfs_launch.sh` does that on the host). No `LD_LIBRARY_PATH` is
needed: the cFS apps resolve their libraries without it (29 apps initialized, 0 load errors, 2026-12-05).

### Spacecraft config: compiled vs loaded

The image is built with upstream's own `cfg/` (`sc-1-cfg` = `sc-mission-config.xml`), but for cFS every
component is compiled regardless of config: `build-fsw` builds the fixed `MISSION_GLOBAL_APPLIST` in
`cfg/nos3_defs/targets.cmake` (all apps' `.so` are in `cf/`), and `sims/CMakeLists.txt` builds every
`components/*/sim/`. `configure.py` (`nos3:config`) only uses the `<enable>` flags to move app lines
above the `!` in `cfg/build/nos3_defs/cpu1_cfe_es_startup.scr`, switch 42 IPC entries and set the sims'
`<active>`. Comparing the image's `cfg/build/nos3_defs/` with a host build for `sc-research-config.xml`,
only that startup script differed (headers, cmake files and tables identical), so `nos3-fsw` mounts the
host's generated `cpu1_cfe_es_startup.scr` read-only over `cf/cfe_es_startup.scr`: the FSW, 42 and the
sims all follow the host `cfg/nos3-mission.xml` (whose `<sc-1-cfg>` `task config-nos3-mission` sets from
`NOS3_SC_CFG_FILE` in `scripts/env.sh`). Without that mount the FSW kept the image's app list
(24 `CFE_APP`s with the mission config vs 29 with the research config, missing `arducam`, `cfdp`,
`sbn`, `spacecop`, `syn`). Not built by any config: an `onair` `.so` (it runs as its own Python
container, `nos3-onair`, which reaches the FSW through SBN on port 2234 via the `sc01-nos-fsw`
alias; it connects once at start, so compose starts it after `nos3-fsw` is healthy, and it only
connects when the config enables `sbn`, as `sc-research-config.xml` does) and `libcmdbus-bridge_sim.so` (`nos-sim-bridge` logs "did NOT load plug-in library").
Re-check the startup-script-only claim when bumping `NOS3_GIT_COMMIT`. `<fsw>fprime` would change the
build, but the Containerfile passes `FSW_SOFTWARE` while the Makefile tests `FLIGHT_SOFTWARE`, so it
would still build cFS.

Build mode: `NOS3_MODE` (`dev`|`development` = the full NOS3 image for every service, as now;
`deploy`|`deployment` = slim per-role runtime images, planned, refused for now). Default in
`scripts/env.sh` (`dev`), override per run with `task docker:doitall NOS3_MODE=...`; `.env` records the
canonical value of the last run. The Taskfile declares `NOS3_MODE: ''` as a literal so the previous
`.env` (loaded via `dotenv:`) cannot carry over, and a shared precondition (`*nos3_mode_check`) on
`docker:build`/`up`/`doitall`/`up:minimum` rejects bad values before anything runs. Two Task
gotchas found doing this: a shell `- task foo` starts a new task process that does not get CLI vars
(use `- task: foo`), and `deps:` run before `preconditions:` (and in parallel), so entry tasks keep
their steps in `cmds:`.

Names above are the `LOCAL_BUILD=true` (default) names. They come from the Taskfile
(`<registry>/<name>:<tag>`): `IMAGE_REGISTRY` is empty for `LOCAL_BUILD=true` and `ghcr.io/haisamido`
for `false`; `IMAGE_TAG` defaults to `dev`. The Taskfile `env:` passes `FORTYTWO_IMAGE_LATEST`,
`YAMCS_IMAGE_LATEST`, `OPENMCT_IMAGE_LATEST`, `NOS3_IMAGE_LATEST` to compose (not via `.env`); compose
falls back to the local names when run without `task`. `LOCAL_BUILD=false` only changes the names so
far - nothing is published to or pulled from ghcr.io yet (only an old `nos3-base-yamcs:dev`, 2025-08-20,
exists there). Kubernetes manifests and `helm/nos3/values.yaml` still use the old `ghcr.io/haisamido/...`
names.

## Moving refs bite

Branches and reused tags change upstream with no change here; a cache miss then pulls new code.
Seen so far:
- **OpenSSL (2026-11):** `NOS3_GIT_COMMIT=dev` picked up `nasa/nos3@b6999ba1` (SpaceCOP, 2026-09-25),
  which added `find_package(OpenSSL REQUIRED)` to `cfg/nos3_defs/arch_build_custom.cmake`.
  FSW build failed until `libssl-dev` was added to `services/nos3-base/Containerfile` (then `services/fsw/`). Then pinned to `v1_07_06`.
- **Open MCT:** `build:example:master` clones `nasa/openmct` master; see `openmct-staleness-error`.

Pin to release tags (`v1_07_06`) or dated tags (`:20261021`). Both are only pinned by convention
(tags can be moved); for a hard pin use a commit hash (clone then `git checkout`) or `image@sha256:...`.

## `ghcr.io/haisamido/nos3-base:dev`

- Built by GitHub Actions in [haisamido/nos3-base](https://github.com/haisamido/nos3-base)
  (`.github/workflows/build-push-images.yml`, linux/amd64 + arm64). Found via the image's
  `org.opencontainers.image.source` / `.revision` labels:
  `docker buildx imagetools inspect ghcr.io/haisamido/nos3-base:dev --format '{{json .Image}}'`.
- Chain: `ubuntu:22.04` -> `haisamido/nos3-64` -> `ghcr.io/haisamido/nos3-64:dev` -> `haisamido/nos3-base@dev`
  (clones `nasa/nos3@dev`, runs `make prep config build-cryptolib build-fsw build-sim build-test`,
  `gsw_yamcs_build.sh`) -> `nos3-base:dev`.
- **Frozen:** `:dev` was last pushed 2025-08-20 from `1371a97` and contains `nasa/nos3` dev as of
  2025-08-08 (`9e69addf`, older than 1.7.4). Since `136272b` (2026-07-02) that repo's CI tags
  `BASE_IMAGE_TAG` instead (`:20260619`, which contains `nasa/nos3` 1.7.5 on `ivvitc/nos3-64:20260619`).
- Its new Taskfile builds a local image named `nos3-base-local:<branch>` (this repo's NOS3 image was
  `nos3-base-local:dev` until 2026-12-05, now `nos3-base:dev`). With `LOCAL_BUILD=false` this repo's
  NOS3 image would be named `ghcr.io/haisamido/nos3-base:dev` - the same as this frozen image.
- Used by the 42 image only. YAMCS used it until 2026-12-05 (and read its MDB from the stale NOS3 tree
  baked into it); YAMCS is now built FROM `nos3-base:dev`, see `yamcs-mdb-source`.

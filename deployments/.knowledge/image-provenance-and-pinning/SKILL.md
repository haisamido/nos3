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
| `nos3-base:dev` / `nos3-base:deployment` (built from `services/nos3-base/` by the build-only compose service `nos3-base`, profile `build`; target = `NOS3_MODE`; was `nos3-base-local:dev`) | `docker.io/ivvitc/nos3-64:20261021` (1.7.6 branch; `20251107` on the 1.7.4 branches) | `nasa/nos3` @ `NOS3_GIT_COMMIT` (`v1_07_06`) | `nos3-fsw` + 23 sim/engine services |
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
`deploy`|`deployment` = slim runtime images, see "Build modes" below). Default in
`scripts/env.sh` (`dev`), override per run with `task docker:doitall NOS3_MODE=...`; `.env` records the
canonical value of the last run. The Taskfile declares `NOS3_MODE: ''` as a literal so the previous
`.env` (loaded via `dotenv:`) cannot carry over, and a shared precondition (`*nos3_mode_check`) on
`docker:build`/`up`/`doitall`/`up:minimum` rejects bad values before anything runs. Two Task
gotchas found doing this: a shell `- task foo` starts a new task process that does not get CLI vars
(use `- task: foo`), and `deps:` run before `preconditions:` (and in parallel), so entry tasks keep
their steps in `cmds:`.

Names above are the `LOCAL_BUILD=true` (default) names. They come from the Taskfile
(`<registry>/<name>:<tag>`): `IMAGE_REGISTRY` is empty for `LOCAL_BUILD=true` and `ghcr.io/haisamido`
for `false`; `IMAGE_TAG` defaults to the mode (`dev` or `deployment`). The Taskfile `env:` passes `FORTYTWO_IMAGE_LATEST`,
`YAMCS_IMAGE_LATEST`, `OPENMCT_IMAGE_LATEST`, `NOS3_IMAGE_LATEST` to compose (not via `.env`); compose
falls back to the local names when run without `task`. `LOCAL_BUILD=false` only changes the names so
far - nothing is published to or pulled from ghcr.io yet (only an old `nos3-base-yamcs:dev`, 2025-08-20,
exists there). Kubernetes manifests and `helm/nos3/values.yaml` still use the old `ghcr.io/haisamido/...`
names.

## Build modes (dev vs deployment)

Every `services/*/Containerfile` has a `dev` target (the full build image: sources, git, toolchains;
last stage, so also the default) and a `deployment` target. Compose builds `target: ${NOS3_MODE:-dev}`;
images are tagged `:dev` / `:deployment` side by side.

fortytwo, yamcs and openmct share one layout, so ARG/ENV and runtime packages are written once:
`base` (plain ubuntu + runtime packages + shared ENV) -> `build` (base + toolchain, clone, compile)
-> `dev` (= build); `deployment` = base + `COPY --from=build` of only the outputs. ARG defaults are
declared once before the first FROM; stages redeclare a bare `ARG` only where a line uses it.
Proxies are not declared or baked in: HTTP(S)_PROXY / NO_PROXY are Docker predefined build args.
nos3-base keeps `build` on the nos3-64 image (cFS/sims toolchain) with a separate slim
`deployment` stage. Sizes (dev / deployment): nos3-base 15 GB / 1.7 GB, yamcs 1.8 GB / 0.5 GB,
fortytwo 5.9 GB / 2.1 GB, openmct 1.9 GB / 1 GB.

- fortytwo: no longer built on `ghcr.io/haisamido/nos3-base:dev`; NOS Engine/ITC libs are copied
  from `NOS3_IMAGE_URI` (nos3-64, same nos_engine 1.6.2 / itc-common 1.10.2 as the FSW).
- yamcs: no longer built on `nos3-base:dev` in either mode; its `components` stage (ubuntu + git)
  clones `nasa/nos3` at `NOS3_GIT_COMMIT` with only the components/ submodules for the XTCE.
  All four images build in one `docker compose build --pull` (none is FROM a local image).
- nos3-base deployment: fsw/build/exe, sims/build/{bin,lib}, cryptolib standalone + libcryptolib.so,
  scripts/, NOS Engine/ITC libs (`/usr/lib/libnos_engine_*`, `libitc_*`), `/usr/local/lib`
  (libgcrypt), plus apt runtime libs found with `ldd` (boost 1.74, xerces, icu70, ...), python3 +
  numpy/redis for OnAIR, procps/netcat for healthchecks, tzdata. Same paths as dev, so compose
  commands and mounts are unchanged.
- yamcs deployment: base (Java 17 JRE + components gsw/) + the self-contained Yamcs bundle `mvn install` puts in
  `MAVEN_REPO_LOCAL/org/yamcs/nos3/*/nos3-*-bundle.tar.gz` (taken from the Maven repo because the
  build tree layout differs between yamcs-nos3 versions: `target/` vs `nos3/target/`), unpacked as
  YAMCS_HOME = working_dir, plus `components/*/gsw` (XTCE). `entrypoint.sh` runs `bin/yamcsd` when
  present, `mvn yamcs:run` otherwise.
- fortytwo deployment: VNC/X runtime, `feh` (fluxbox's fbsetbg pops up an error without a wallpaper
  setter), the 42 binary + Model/World/Kit/InOut, and the NOS Engine/ITC libs with their
  boost/xerces deps. 42 `dlopen()`s `libnos_engine_client_cxx11.so` in NOS3 time mode, so `ldd ./42`
  does not show it; without it 42 exits "NOS3 shared object libraries required for NOS3 time mode
  were not loaded", and Yamcs mission time goes bogus (year 3448 / 0001), which breaks `sidecar`'s
  print. No git/compilers, so `RECOMPILE=true` is dev-only. 42's output is kept in `/tmp/42.log`.
- `nos3-base` is a build-only compose service (profile `build`, first in compose.yaml); `nos3-fsw`
  and the sims only reference the image. `docker compose build nos3-base` works without `--profile`.

Gotchas found doing this:
- Task: a var template only sees vars declared above it, so `NOS3_MODE: ''` is declared first
  (`IMAGE_TAG` above it once resolved to `dev` and the slim build overwrote `nos3-base:dev`).
- Ubuntu 22.04's git 2.34 rejects `git submodule update -j4`; use `--jobs 4`.
- When checking a slim image, check `dlopen`ed libraries too (grep Source for `dlopen`), not only `ldd`.
- The fortytwo healthcheck `pgrep -f 42` also matches the xterm/bash wrapper, so it stays healthy
  after 42 dies.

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

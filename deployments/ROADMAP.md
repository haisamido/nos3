# Deployment roadmap

Improvement backlog for the NOS3 container deployment in `deployments/`, aimed at making it
reproducible, maintainable, robust, observable, testable, extensible, fast to build, secure and
documented.

Written 2026-12-04, against `nos3#772-docker-compose-1.7.6-works` (nasa/nos3 `v1_07_06`).
Each item names the problem that motivated it; background is in [`.knowledge/`](.knowledge/README.md).

Effort: **S** = under an hour, **M** = about half a day, **L** = a day or more.

## 1. Reproducible: one version source, no moving parts

| # | Improvement | Why | Effort |
|---|---|---|---|
| 1.1 | Build the NOS3 image from the checkout (`COPY` the repo), *or* from one pinned `NOS3_GIT_COMMIT` with config generated inside the image. Do not mix the two. | Binaries came from a GitHub clone while config was bind-mounted from the local `cfg/build`, which produced a 1.7.4 config / 1.7.6 binary mismatch. | L |
| 1.2 | Derive external pins from the checkout: the 42 ref from `scripts/cfg/prepare.sh`, the `nos3-64` tag from `scripts/env.sh` (`DBOX`), the YAMCS commit from the `gsw/yamcs` submodule pointer. | 42, `nos3-64` and YAMCS each drifted separately from the NOS3 release. | M |
| 1.3 | Pin every moving ref: YAMCS `nos3-dev` → `7be4485` (what `v1_07_06` pins); both Open MCT `master` clones → tag or commit; `ghcr.io/haisamido/nos3-base:dev`; `ubuntu:25.04` → digest. | The OpenSSL build break, the Open MCT `stalenessUtils` error, and a YAMCS image silently frozen at its 2026-11-05 build by the layer cache. | S–M |
| 1.4 | Give YAMCS its MDB (XTCE) from the same tree: mount `components/` read-only into `nos3-gsw`, or bake in the same commit. *Done 2026-12-05 differently: YAMCS is built FROM the NOS3 image (`nos3-base`), which has the release's `components/`.* | `generic_radio` housekeeping decoded shifted because the XTCE came from an Aug-2025 copy baked into `nos3-base:dev`. | S |
| 1.5 | Stop depending on `ghcr.io/haisamido/nos3-base:dev`: build the 42 and YAMCS images `FROM` a small, explicit base. *Done 2026-12-07: YAMCS (2026-12-05) and now 42 build on their own `ubuntu:22.04` base stage; 42 takes the NOS Engine libs from `ivvitc/nos3-64`. Both have slim `deployment` targets (`NOS3_MODE=deployment`).* | That image is frozen, carries a full unused NOS3 build, and is not built from this repo. | M |
| 1.6 | Consider pinning images by digest (`image@sha256:…`). | Tags are pinned only by convention. | S |

## 2. Maintainable: fewer local copies and overrides

| # | Improvement | Why | Effort |
|---|---|---|---|
| 2.1 | Fix or remove the `services/fsw/scripts/cfg/prepare.sh` copy: it sources a non-existent `scripts/cfg/env.sh` and has an invalid `${$USER_FPRIME_PATH}`. Better: skip `make prep` and `mkdir` the needed folders in the Containerfile. *Done 2026-12-05: `make prep` replaced by `mkdir -p ~/.nos3/42`; the copy is in `services/TODELETE-fsw/`.* | A silently broken override whose real effect is only to stop upstream's prep (Docker pulls, 42 build, pip installs) from running in the image build. | S |
| 2.2 | Clean up leftovers (deletion requires explicit approval): ~~`deployments/nos3/cfg/`~~ (unused Oct-2025 snapshot; *removed 2026-12-07*), `templates/env.template` (unused, stale), `services/fortytwo/DEFUNCTS/`, hand-written K8s configmaps still on `nos3-64:20251107`. | `deployments/nos3/cfg/` was easily mistaken for the live config. | S |
| 2.3 | Rename for clarity: `services/fsw` → `services/nos3` (it builds the image 24 services run); `nos3-base-local:dev` → e.g. `nos3:${NOS3_GIT_COMMIT}`. *Folder done 2026-12-05 as `services/nos3-base/`; the FSW container now runs upstream `scripts/fsw/fsw_respawn.sh` (no local entrypoint); image renamed `nos3-base-local:dev` → `nos3-base:dev`.* | Misleading folder name; the image name collides with the `haisamido/nos3-base` repo's local build. | S–M |
| 2.4 | Use a compose extension/anchor (`x-sim: &sim`) for the ~20 near-identical sim services (image, `env_file`, network, `nos3-simulator.xml` mount). | `compose.yaml` is ~900 lines; one mount change means ~21 edits. | M |
| 2.5 | One `.env` generator: values only in `scripts/env.sh`, no duplicated defaults (`NOS3_CFG_PATH` has defaults in four places). | Drift between `env.sh`, the Taskfiles and the template. | S |
| 2.6 | Local-only names for locally built images, or `pull_policy: build`. *Partly done 2026-12-05: `LOCAL_BUILD=true` names are local-only (`nos3-base-*:dev`); a pull mode is still to do.* | `docker compose pull` would replace local builds with stale `ghcr.io/haisamido/…:dev` images. | S |

## 3. Robust: startup ordering and health

| # | Improvement | Why | Effort |
|---|---|---|---|
| 3.1 | Make `task sidecar` wait for the radio path, or retry `TO_ENABLE_OUTPUT` until `radio-in` > 0. | On 1.7.6 the enable command can reach cryptolib before it is connected to the radio sim and be dropped (`radio-out` still counts it). | S |
| 3.2 | Real healthchecks per service (FSW: `core-cpu1` and TO enabled; radio: 8010 bound and connected; 42: 4286 listening) used in `depends_on: condition: service_healthy`. | A `pgrep` healthcheck matched itself and reported a dead cryptolib as healthy; services started before their dependencies were ready. | M |
| 3.3 | Sim-clock watchdog: detect a time-driver stall (0 CPU, all link counts flat) and alert or restart. | Intermittent NOS Engine lock-step hang (seen with 42 `dev_20260403` under CPU pressure). | M |
| 3.4 | Fix or gate services that exit at startup: `onair` (`ModuleNotFoundError: numpy`), `cam-sim`/`thruster-sim` when inactive. Use compose `profiles:` for optional services. *2026-12-07: `onair` now starts on 1.7.6 (no numpy error) and, with `sc-research-config.xml` (SBN enabled), connects to the FSW's SBN once it waits for `nos3-fsw` healthy; with the mission config it still runs idle (SBN off).* | Noise in `task docker:ps:check`; wasted containers. | S |
| 3.5 | Resource limits (`cpus`, `mem_limit`) for 42 and YAMCS; decide on 42 graphics (Map window off, or `Graphics Front End? FALSE` for headless runs). | 42 used ~127% CPU on software OpenGL (llvmpipe); Docker Desktop hung once. | S |
| 3.6 | Report root causes upstream: `generic_adcs.xtce` `MODE_Type` lacks `3=INERTIAL`; Open MCT staleness race; `spacecop-ce` Makefile `$$(COVERAGEDIR)`; new 42's hang under CPU pressure. | Avoid carrying local workarounds indefinitely. | S each |

## 4. Observable and operable

| # | Improvement | Why | Effort |
|---|---|---|---|
| 4.1 | `task monitor`: link-count watcher reporting FLOWING / STALL / PARTIAL / commands sent, with a heartbeat. | Stall monitoring was done ad hoc for every test run. | S |
| 4.2 | `task status`: link counts, per-container health and CPU, running 42 / NOS3 / config versions in one view. | Answering "what is actually running?" needed many manual checks. | S |
| 4.3 | OCI version labels on images (`org.opencontainers.image.revision`, NOS3 / 42 / YAMCS refs), shown by `task status`. | Provenance currently requires `git log` inside containers. | S |
| 4.4 | More verified commanding tasks like `task adcs:set-mode` (TO enable, NOOP, mode sweep), each checking `radio-out` +1 and the FSW event or telemetry. | Scriptable, repeatable operations. | S each |
| 4.5 | Central logs (Loki/Grafana, as used for other missions) for the NOS3 containers. | Grepping ~25 containers' `docker logs` by hand. | M |

## 5. Testable: automated checks

| # | Improvement | Why | Effort |
|---|---|---|---|
| 5.1 | `task test:smoke`: up; N minutes without a stall; `radio-in` growing; `adcs:set-mode` verified; cryptolib CPU below a threshold; down. | Codifies the manual acceptance checks. | M |
| 5.2 | `task check:upstream-pins`: compare deployment pins and overrides with the checkout's upstream files; fail on drift. | Automates the merge checklist in `.knowledge/upstream-nos3-merge`. | S |
| 5.3 | CI (GitHub Actions): Containerfile lint (`docker buildx build --check`), `docker compose config`, `bash -n` on scripts, `check:upstream-pins`; nightly smoke test against upstream `dev` for early warning. | Catch breakage before `task docker:up` does. | M–L |
| 5.4 | Re-test `nos3#772-docker-compose-1.7.4-works` periodically, or retire it once 1.7.6 has a longer track record. | An unexercised fallback rots. | S |

## 6. Extensible: more spacecraft, ground software, platforms

| # | Improvement | Why | Effort |
|---|---|---|---|
| 6.1 | Parameterize per spacecraft: generate compose (or Helm values) per `SPACECRAFT` with derived ports and networks. | Upstream supports multiple spacecraft and ground stations; compose is single-spacecraft. | L |
| 6.2 | Select ground software with compose `profiles:` (YAMCS / COSMOS / OpenC3 / AIT). | `gsw/ait` ships its own compose; the others exist upstream. | M |
| 6.3 | Keep Compose and Kubernetes in sync from one source (Helm, or compose → kompose); no hand-written configmaps. | K8s configmaps lag behind (`nos3-64:20251107`). Since 2026-12-05 the image names also differ: compose uses `nos3-base-*:dev` locally, K8s/Helm still `ghcr.io/haisamido/nos3-base-*:dev`. | L |
| 6.4 | Optional features as configuration toggles: SpaceCOP, CFDP, blackboard/shared-memory sims, RF in-view criteria (`occulted`/`cnr`) and delays. | 1.7.6 added several optional features. | M |

## 7. Fast to build

| # | Improvement | Why | Effort |
|---|---|---|---|
| 7.1 | Separate `RUN` steps for each clone and its build (42, NOS3), so downloads stay cached when build steps change. | 42's ~330 MB clone was re-downloaded several times. | S |
| 7.2 | Push prebuilt images per version to a registry (42 per ref, NOS3 per release) and pull them; build locally only for development. | GitHub downloads from inside the Docker VM ran at ~127–650 KiB/s. | M |
| 7.3 | BuildKit cache mounts for apt, npm, Maven and Julia downloads. | Repeated large downloads (Julia ~300 MB). | S–M |
| 7.4 | Disable or document Docker Scout background SBOM indexing during builds. | It competed with builds for CPU. | S |

## 8. Secure

| # | Improvement | Why | Effort |
|---|---|---|---|
| 8.1 | Move secrets out of build args (`VNC_PASSWORD`, `foobar`) to BuildKit secrets or runtime environment variables. | `docker buildx build --check` reports `SecretsUsedInArgOrEnv`. | S |
| 8.2 | Remove `git config --global http.sslVerify false`, passwordless `sudo`, and `chmod 777` / world-writable files where possible. | Present in the FSW Containerfile and `task set-permissions`. | S–M |
| 8.3 | Avoid running as root where possible; bind YAMCS, VNC and Open MCT ports to `127.0.0.1` by default. | Services are currently reachable from the LAN. | S |

## 9. Documented

| # | Improvement | Why | Effort |
|---|---|---|---|
| 9.1 | Refresh `deployments/README.md`: carry over the image provenance diagram, the task list, link meanings, and a pointer to `.knowledge/`. | The README still has "Ignore the below for now" and no provenance diagram on this branch. | S |
| 9.2 | Version matrix in `.knowledge/` per branch: NOS3 release, 42, `nos3-64`, YAMCS, Open MCT, cryptolib source. | "Which version goes with which" came up repeatedly. | S |
| 9.3 | Architecture note: containers, networks, ports, the NOS Engine time hand-off, the TC/TM path. | Knowledge is spread across several notes. | M |

## Suggested order

1. Quick fixes for known problems: **3.1** (`sidecar` wait), **1.3** (pin YAMCS / Open MCT), **1.4** (mount `components/` into YAMCS), **7.1** (split clone and build).
2. Turn manual checks into commands: **4.1** (`task monitor`), **5.1** (`task test:smoke`).
3. Structural fix for version mismatches: **1.1** + **1.2** (one version source).
4. Extensibility: **2.4** (compose anchors), **6.1** (per-spacecraft generation).

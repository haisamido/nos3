---
name: radio-cryptolib-link
description: Diagnose YAMCS radio-in staying at 0 - the TC/TM path through cryptolib and the radio sim, the TCP startup race, the healthcheck false positive, the GENERIC_RADIO_42_PROVIDER / 42 CommLink dependency, and the commands to check each hop.
---

# Radio / cryptolib link (YAMCS `radio-in` = 0)

## Path

```
TC: YAMCS radio-out --UDP 6010--> cryptolib --TCP 8010--> radio-sim --UDP 5010--> nos-fsw
TM: nos-fsw --UDP 5011--> radio-sim --TCP 8011--> cryptolib --UDP 6011--> YAMCS radio-in
```
cryptolib (`./support/standalone`) and the radio sim run in one container,
`nos3-<mission>-<sc>-radio-sim-cryptolib` (aliases `radio-sim`, `cryptolib`), started by
`services/radio-sim/entrypoint2.sh`. cryptolib sends TM to `GSW_HOSTNAME` = `cosmos`, an alias of
the YAMCS container. `radio-in` counts **telemetry arriving**, not commands; `radio-out` counts
commands sent. The debug path (`debug-in` 5013 / `debug-out` 5012) bypasses all of this.

## Check each hop

```bash
# link counters
curl -s localhost:8090/api/links/nos3 | python3 -c 'import json,sys;[print(l["name"],l.get("dataInCount",0),l.get("dataOutCount",0)) for l in json.load(sys.stdin)["links"]]'
# is cryptolib actually running? (expect both processes)
docker exec nos3-m01-sc01-radio-sim-cryptolib ps -eo pid,etime,args | grep -E 'standalone|single-sim'
# connection story
docker logs nos3-m01-sc01-radio-sim-cryptolib 2>&1 | grep -E 'tcp_init|Connect failed|Successfully connected|restarting|4286'
```

## Known failure modes (2026-12)

1. **Startup race, cryptolib dies.** In TCP mode cryptolib connects once to `radio-sim:8010`.
   The radio sim only binds 8010 after its 42 connection, so cryptolib started at the same time
   logs `tcp_init: Connect failed to radio-sim:8010` and exits; the radio sim later gives up on
   `cryptolib:8011` after 30 tries. Commands then vanish and `radio-in` stays 0.
   The local `standalone.c` override predates upstream's 30x retry (`nasa/nos3@6ded6e53`).
   Fix in repo: `entrypoint2.sh` restarts `standalone` whenever it exits. Do not "wait for 8010"
   with a probe: the radio sim accepts a single connection there and the probe would consume it.
2. **Healthcheck false positive.** `pgrep -f ./support/standalone` matched the healthcheck's own
   `sh -c` command line, so the container showed healthy with cryptolib dead. Fixed by anchoring:
   `pgrep -f '^\./support/standalone'`.
3. **42-gated radio provider (1.7.6 config).** `cfg/sims/nos3-simulator.xml` at 1.7.6 uses
   `GENERIC_RADIO_42_PROVIDER` (port 4286, RF in-view/delay, `nasa/nos3` #848), which forwards only
   with 42 `CommLink` data. 42 `nos3-main` (`4ab8422`, 2025-07-08) has no CommLink code, so the radio
   connects to 4286 but never forwards. Needs 42 `dev_20260403` (`eda252b`; has
   `Inp_CommLink.txt`, CommLink in `42exec.c`/`42types.h`). Fallback: the old
   `GENERIC_RADIO_PROVIDER` block is still in the XML, commented out.

## Test results so far

| Repo commit | 42 | Radio provider | radio-in |
|---|---|---|---|
| `b75faeb9` (1.7.4 cfg) | `nos3-main` | `GENERIC_RADIO_PROVIDER` | > 0 |
| `728a17ca` (1.7.6 cfg) | `nos3-main` | `GENERIC_RADIO_42_PROVIDER` | 0 |
| `b75faeb9` + restart loop + 42 pin | `dev_20260403` | `GENERIC_RADIO_PROVIDER` | 2655 (no cryptolib restarts needed) |
| `728a17ca` + restart loop + 42 pin | `dev_20260403` | `GENERIC_RADIO_42_PROVIDER` | **not yet tested** |

## Open items

- Replace the stale `standalone.c` override with upstream's file plus a build-time patch that only
  removes the `printf(CRYPTO_PROMPT)` spam (same pattern as the noVNC patch). The override's main
  loop is an empty `while`, so it likely spins a CPU core (not measured).
- Restarting only the radio container is not enough: 42 does not accept a new radio connection on
  4286, so restart the whole stack (`docker compose ... down` / `up -d`).

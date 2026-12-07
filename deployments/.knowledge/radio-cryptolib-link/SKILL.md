---
name: radio-cryptolib-link
description: Diagnose YAMCS link counts - what radio-in, radio-out, truth42-in and debug-in mean, radio-in stuck at 0 (cryptolib TCP startup race, radio sim last on 42's 4286, healthcheck false positive, GENERIC_RADIO_42_PROVIDER / 42 CommLink, TO_ENABLE_OUTPUT), all links freezing together (sim clock hang with the new 42 on the 1.7.4 cfg), and the commands to check each hop.
---

# Radio / cryptolib link (YAMCS `radio-in` = 0)

## Path

```
TC: YAMCS radio-out --UDP 6010--> cryptolib --TCP 8010--> radio-sim --UDP 5010--> nos-fsw
TM: nos-fsw --UDP 5011--> radio-sim --TCP 8011--> cryptolib --UDP 6011--> YAMCS radio-in
```
The radio sim and cryptolib (`./support/standalone`) run as two compose services, as upstream's
`scripts/fsw/fsw_cfs_launch.sh` runs them: `nos3-radio-sim` (container `nos3-<mission>-<sc>-radio-sim`,
alias `radio-sim`, env `TCP_GROUND=1`, `MULTI_GDS=0`) and `nos3-cryptolib` (container
`nos3-<mission>-<sc>-cryptolib`, alias `cryptolib`, env `STANDALONE_TCP=1`, `CRYPTO_HOST=cryptolib`,
`GSWALIAS=cosmos`, `stdin_open: true`, `restart: on-failure`). cryptolib sends TM to `cosmos`, an
alias of the YAMCS container. (Until 2026-12-05 they shared one container,
`nos3-radio-sim-cryptolib`, started by `services/radio-sim/entrypoint2.sh`; that block is kept
commented in `compose.yaml`.)

| Link | Direction | Meaning | Its count proves |
|---|---|---|---|
| `radio-out` | TC, YAMCS -> SC (UDP 6010) | commands via cryptolib + radio | Yamcs **sent** it (UDP: not delivery; it counted while cryptolib was dead) |
| `radio-in` | TM, SC -> YAMCS (UDP 6011) | FSW telemetry via radio + cryptolib | full downlink works; needs `/CFS/CMD/TO_ENABLE_OUTPUT` (sent by `task sidecar` at the end of `task docker:up`) |
| `truth42-in` | 42 -> YAMCS (UDP 5111) | simulated SC truth state via `truth42sim`; drives Yamcs simulation time | 42 + truth42sim run (independent of radio/cryptolib) |
| `debug-out` / `debug-in` | TC / TM (5012 / 5013) | direct FSW path (TO_LAB), bypasses radio/cryptolib | FSW alive when radio path is down |

Quick triage: `truth42-in` grows but `radio-in` doesn't -> radio downlink or TO output; nothing
grows -> sim clock (see "Sim clock hang" below). Delivery of a command shows on the spacecraft side
(e.g. FSW `***ADCS*** Changed mode to: N`, `/GENERIC_ADCS/GENERIC_ADCS_GNC/MODE`);
`task adcs:set-mode MODE=N` checks `radio-out` +1 and prints what to look for.
A stack started with plain `docker compose up` (no `task sidecar`) shows `radio-in` = 0 by design.

## Check each hop

```bash
# link counters
curl -s localhost:8090/api/links/nos3 | python3 -c 'import json,sys;[print(l["name"],l.get("dataInCount",0),l.get("dataOutCount",0)) for l in json.load(sys.stdin)["links"]]'
# are both running? (RestartCount > 0 on cryptolib = it hit the startup race and was restarted)
docker inspect -f '{{.Name}} {{.State.Status}} restarts={{.RestartCount}}' nos3-m01-sc01-radio-sim nos3-m01-sc01-cryptolib
# connection story
docker logs nos3-m01-sc01-cryptolib 2>&1 | grep -E 'tcp_init|Connect failed|Successfully connected'
docker logs nos3-m01-sc01-radio-sim 2>&1 | grep -E 'Connect failed|Successfully connected|4286'
```

## Known failure modes (2026-12)

1. **Startup race, cryptolib dies.** In TCP mode cryptolib connects once to `radio-sim:8010`.
   The radio sim only binds 8010 after its 42 connection, so cryptolib started at the same time
   logs `tcp_init: Connect failed to radio-sim:8010` and exits; the radio sim later gives up on
   `cryptolib:8011` after 30 tries. Commands then vanish and `radio-in` stays 0.
   The local `standalone.c` override predates upstream's 30x retry (`nasa/nos3@6ded6e53`); on the
   1.7.6 branch upstream's file is built and connected with 0 restarts.
   Fix in repo: `nos3-cryptolib` has `restart: on-failure`, so compose restarts `standalone` if it
   exits (earlier, in the shared container, `entrypoint2.sh` did this). Do not "wait for 8010"
   with a probe: the radio sim accepts a single connection there and the probe would consume it.
   Why the radio sim is late: 42 opens its IPC server ports one at a time in `Inp_IPC.txt` order and
   blocks in `accept()` on each (`Kit/Source/iokit.c` `InitSocketServer`); 4286 is the last, so the
   radio sim reaches 42 (and opens 8010) only after every other 42 client has connected. Its
   `could not connect socket for host fortytwo, port 4286 ... retrying` warnings at startup are
   normal, and its 42 provider logs nothing on success. Do not probe 42's ports either (one client
   per port; a probe takes the sim's slot).
2. **Healthcheck false positive.** `pgrep -f ./support/standalone` matched the healthcheck's own
   `sh -c` command line, so the container showed healthy with cryptolib dead. Fixed by anchoring:
   `pgrep -f '^\./support/standalone'`.
3. **42-gated radio provider (1.7.6 config).** `cfg/sims/nos3-simulator.xml` at 1.7.6 uses
   `GENERIC_RADIO_42_PROVIDER` (port 4286, RF in-view/delay, `nasa/nos3` #848), which forwards only
   with 42 `CommLink` data. 42 `nos3-main` (`4ab8422`, 2025-07-08) has no CommLink code, so the radio
   connects to 4286 but never forwards. Needs 42 `dev_20260403` (`eda252b`; has
   `Inp_CommLink.txt`, CommLink in `42exec.c`/`42types.h`). Fallback: the old
   `GENERIC_RADIO_PROVIDER` block is still in the XML, commented out.
4. **Sim clock hang (intermittent; cause not yet established).** All of `truth42-in`, `radio-in`, `debug-in` stop
   together while Yamcs links stay `OK`. The time driver is alive but at 0 CPU with all threads in
   `futex_do_wait` (lock-step tick hand-off waiting on a client); 42 and the sims idle waiting for
   a tick; nothing crashed. Seen with 42 `dev_20260403` while the cryptolib override busy-looped
   (~100% CPU) - 1.7.4 cfg after ~100 s and ~16.5 min, 1.7.6 cfg after ~2 min; not seen with 42
   `nos3-main` (same spin) in 36.5 min, nor with `dev_20260403` + upstream cryptolib (~0% CPU) in ~30 min.
   See `fortytwo-vnc-image` for the table. Recover with `task docker:down && task docker:up`. Checks:
   `docker exec nos3-m01-sc01-nos-time-driver awk '{print $14+$15}' /proc/1/stat` twice (no change =
   blocked); the time driver is a curses app, so `docker logs` timestamps lag the real stop.
   Not the cause: `cam-sim`/`thruster-sim` (`<active>false</active>`, exit at start), `onair`
   (`ModuleNotFoundError: numpy`).
   2026-12-05, 1.7.6 cfg, 42 `dev_20260403`, upstream cryptolib (~1.6% CPU): froze within seconds
   of startup (time driver output stopped 11:32:34; `truth42-in`=1). That run also had a
   `LOCAL_BUILD=true` line in `.env` (unused by any program; since reverted) and the next run without
   it was clean. Also observed in that run: on 1.7.6 `thruster-sim` is active and 42 serves it on 4280
   (`Thruster IPC: RX, SERVER`), but compose starts it only after `nos3-fortytwo` *and* `nos3-fsw` are
   healthy, so it started at 11:32:45 and needed 6 retries to connect - after the clock had stopped.
   A late 42 IPC client during startup is a candidate trigger (not proven).

5. **`TO_ENABLE_OUTPUT` sent before the radio path is up (1.7.6).** `task docker:up` runs `sidecar` once, as
   soon as Yamcs is ready. On 1.7.6 the radio path waits for 42's CommLink (4286) and the cryptolib
   connect, so `sidecar`'s command can reach a cryptolib not yet connected to the radio and be dropped
   (`radio-out` still counts it). Symptom: FSW logs only `TO_LAB_APP ... telemetry output enabled`.
   Fix: `task sidecar` again once `Successfully connected to TCP server!` is in the radio log. Seen once
   with the override cryptolib; with upstream cryptolib it connected in time.

## Test results so far

| Repo commit | 42 | Radio provider | radio-in | Sim clock |
|---|---|---|---|---|
| `b75faeb9` (1.7.4 cfg) | `nos3-main` | `GENERIC_RADIO_PROVIDER` | > 0 | ok |
| `728a17ca` (1.7.6 cfg) | `nos3-main` | `GENERIC_RADIO_42_PROVIDER` | 0 | - |
| `b75faeb9` + restart loop + 42 pin | `dev_20260403` | `GENERIC_RADIO_PROVIDER` | 2655 | hung after ~100 s / ~16.5 min (2026-12-04) |
| `3598be0d` (1.7.4 cfg) | `nos3-main` | `GENERIC_RADIO_PROVIDER` | 34k+ | 36.5 min clean (2026-12-04) |
| `15eb4c6d` (1.7.6) + pins, override cryptolib | `dev_20260403` | `GENERIC_RADIO_42_PROVIDER` | 0 (TO enable lost, see 5) | hung after ~2 min 11 s |
| `15eb4c6d` (1.7.6) + pins + upstream cryptolib | `dev_20260403` | `GENERIC_RADIO_42_PROVIDER` | 26k+, commands verified | ~30 min clean (2026-12-04) |

## Open items

- Done on the 1.7.6 branch: upstream `standalone.c` built unmodified; `stdin_open: true` on
  `nos3-cryptolib` keeps stdin open so `fgets` blocks: ~0% CPU (was ~100% with the override), no
  prompt spam. (In the shared container `entrypoint2.sh` did this with `< <(tail -f /dev/null)`.)
  The old override was deleted 2026-12-04 (in git history before that date).
- YAMCS starts before `nos3-cryptolib` (which waits for gsw healthy), so `radio-out` logs
  `Failed to startUp: java.net.UnknownHostException: cryptolib` once; `task sidecar` disables and
  re-enables the link, after which it shows `OK, sending to cryptolib:6010`.
- `sidecar` should wait for (or retry until) the radio path is up; see failure mode 5.
- YAMCS labels `/GENERIC_ADCS/GENERIC_ADCS_GNC/MODE` = 3 as `UNDEF`: upstream `generic_adcs.xtce`
  `MODE_Type` lacks `3=INERTIAL` (the command type has it). Report upstream.
- Restarting only the radio container (`nos3-radio-sim`) is not enough: 42 does not accept a new
  radio connection on 4286, so restart the whole stack (`task docker:doitall`).

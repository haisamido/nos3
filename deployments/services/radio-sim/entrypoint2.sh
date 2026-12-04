#!/bin/bash -x

cd /home/nos3/builds/nos3/sims/build/bin
pkill -f ./nos3-single-simulator
./nos3-single-simulator -f ./nos3-simulator.xml generic-radio-sim &

# CryptoLib (TCP mode) must connect to radio-sim:8010, which the radio sim only
# opens after it has connected to 42. Upstream standalone retries that connect 30x;
# the loop below restarts it if it still exits (the old local override did not retry).
# Probing 8010 to "wait" for it is not safe: the radio sim accepts a single connection there.
cd /home/nos3/builds/nos3/gsw/build
pkill -f ./support/standalone
(
  while true; do
    # Why the stdin redirect: standalone's main loop is printf("cryptolib> ") + fgets(stdin).
    # Run in the background here, its stdin would be /dev/null, so fgets returns EOF at once and
    # the loop spins at ~100% CPU flooding the log with prompts (why the local standalone.c
    # override existed). `tail -f /dev/null` never ends and never writes, so fgets just blocks:
    # ~0% CPU, no prompt spam, upstream source unmodified (measured 2026-12-04).
    # Process substitution, not `tail -f /dev/null | standalone`: bash waits for every command in
    # a pipe and tail never exits, so a pipe would stop this loop from ever restarting standalone.
    # Each restart leaves one idle `tail` behind (harmless).
    ./support/standalone < <(tail -f /dev/null)
    echo "cryptolib standalone exited with status $?, restarting in 2s"
    sleep 2
  done
) &

cd -

tail -f /dev/null

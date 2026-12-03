#!/bin/bash -x

cd /home/nos3/builds/nos3/sims/build/bin
pkill -f ./nos3-single-simulator
./nos3-single-simulator -f ./nos3-simulator.xml generic-radio-sim &

# CryptoLib (TCP mode) must connect to radio-sim:8010, which the radio sim only
# opens after it has connected to 42. This standalone build exits if that first
# connect fails, so restart it until it stays up. (Probing 8010 instead is not
# safe: the radio sim accepts a single connection there.)
cd /home/nos3/builds/nos3/gsw/build
pkill -f ./support/standalone
(
  while true; do
    ./support/standalone
    echo "cryptolib standalone exited with status $?, restarting in 2s"
    sleep 2
  done
) &

cd -

tail -f /dev/null

#!/bin/bash

pkill -9 java

# deployment image (NOS3_MODE=deployment): the Yamcs bundle, data in ./yamcs-data (etc/yamcs.yaml
# dataDir); dev image: the Maven build tree, data in YAMCS_DATA_DIR
if [ -x ./bin/yamcsd ]; then
  YAMCS_DATA_DIR=$(pwd)/yamcs-data
fi
rm -rf ${YAMCS_DATA_DIR}/_global.rdb/LOCK
rm -rf ${YAMCS_DATA_DIR}/nos3.rdb/LOCK

mkdir -p /tmp/nos3
mkdir -p /tmp/nos3/data
mkdir -p /tmp/nos3/data/cam
mkdir -p /tmp/nos3/data/evs
mkdir -p /tmp/nos3/data/hk
mkdir -p /tmp/nos3/data/inst
mkdir -p /tmp/nos3/uplink

# Start YAMCS server
if [ -x ./bin/yamcsd ]; then
  ./bin/yamcsd
else
  mvn -X ${MAVEN_HTTPS_PROXY} -Dmaven.repo.local=${MAVEN_REPO_LOCAL} -DCOMPONENT_DIR=${COMPONENT_DIR} yamcs:run
fi

tail -f /dev/null

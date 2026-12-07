#!/bin/bash

rm -f /tmp/.X1-lock || true
rm -f /tmp/.X11-unix/X1 || true

pkill -9 -f vncserver || true
pkill -9 -f Xvnc || true
pkill -9 -f websockify || true

/opt/TurboVNC/bin/vncserver -securitytypes tlsnone,x509none,none && \
  sleep 5 && \
  websockify -D \
    --web=/usr/share/novnc/ \
    --cert=~/novnc.pem 80 localhost:5901 
    
export DISPLAY=${DISPLAY:-:1}
export DIR=/opt/nasa-itc
export GIT_FOLDER=${GIT_FOLDER}

xterm &

rm -rf /opt/nasa-itc/42/NO3InOut/{*.42,*.csv} 

if [ "$RECOMPILE" == "true" ]; then
  cd /opt/nasa-itc/42 && \
    git fetch && \
    git checkout ${GIT_COMMIT} && \
    git pull origin && \
    git submodule update && \
    make clean && \
    make -j2
fi

STARTUP_FOLDER=${STARTUP_FOLDER:-NO3InOut}

# 42's output is also kept in /tmp/42.log, and the xterm stays open after 42 exits, so a crash
# can be read (docker exec ... cat /tmp/42.log) instead of disappearing with the window
cd /opt/nasa-itc/42 && \
  xterm -e bash -c "./42 ${STARTUP_FOLDER} 2>&1 | tee /tmp/42.log; echo \"42 exited: \${PIPESTATUS[0]}\" | tee -a /tmp/42.log; sleep infinity" &

echo "Started 42 with PID $!"

tail -f /dev/null

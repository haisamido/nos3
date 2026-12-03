#!/usr/bin/env bash
#
# Issue /GENERIC_ADCS/CMD/GENERIC_ADCS_SET_MODE_CC through a Yamcs server's REST API,
# i.e. what the web UI does at
#   http://localhost:8090/commanding/send/GENERIC_ADCS/CMD/GENERIC_ADCS_SET_MODE_CC?c=nos3__realtime

set -euo pipefail

usage() {
  cat <<-EOF

  Usage: $(basename "$0") [-h] [-m MODE] [-P protocol] [-s server] [-p port] [-i instance] [-R processor] [-n]

  Purpose: set the ADCS GNC mode by issuing GENERIC_ADCS_SET_MODE_CC (argument GNC_MODE).

  Options:
    -h               help
    -m MODE          0|PASSIVE  1|BDOT  2|SUNSAFE  3|INERTIAL   Default: 1 (BDOT)
                     (numbers are the GNC_MODE raw values, as FSW reports them:
                      "ADCS 20: ***ADCS*** Changed mode to: 2" = SUNSAFE)
    -P protocol      <http|https>          Default: http
    -s server        Yamcs server address  Default: localhost
    -p port          Yamcs port            Default: 8090
    -i instance      Yamcs instance        Default: nos3
    -R processor     Yamcs processor       Default: realtime
    -n               dry run: Yamcs validates and encodes the command but does not send it

  Eg.:
    $(basename "$0")              # BDOT (1)
    $(basename "$0") -m 2         # SUNSAFE
    $(basename "$0") -m INERTIAL -s localhost -p 8090

EOF
}

# Defaults
MODE=1
PROTOCOL=http
SERVER=localhost
PORT=8090
INSTANCE=nos3
PROCESSOR=realtime
DRY_RUN=false
COMMAND=/GENERIC_ADCS/CMD/GENERIC_ADCS_SET_MODE_CC

while getopts ":hm:P:s:p:i:R:n" opt; do
  case "${opt}" in
    h) usage; exit 0 ;;
    m) MODE="${OPTARG}" ;;
    P) PROTOCOL="${OPTARG}" ;;
    s) SERVER="${OPTARG}" ;;
    p) PORT="${OPTARG}" ;;
    i) INSTANCE="${OPTARG}" ;;
    R) PROCESSOR="${OPTARG}" ;;
    n) DRY_RUN=true ;;
    :)  echo "ERROR: option -${OPTARG} requires an argument" >&2; usage; exit 1 ;;
    \?) echo "ERROR: invalid option -${OPTARG}" >&2; usage; exit 1 ;;
  esac
done

# Empty values (e.g. an unset Taskfile/.env variable) fall back to defaults
MODE=${MODE:-1}; SERVER=${SERVER:-localhost}; PORT=${PORT:-8090}

# Map the requested mode to the GNC_MODE enumeration label (raw values as in the XTCE / FSW)
case "$(echo "${MODE}" | tr '[:lower:]' '[:upper:]')" in
  0|PASSIVE)  GNC_MODE=PASSIVE;  GNC_RAW=0 ;;
  1|BDOT)     GNC_MODE=BDOT;     GNC_RAW=1 ;;
  2|SUNSAFE)  GNC_MODE=SUNSAFE;  GNC_RAW=2 ;;
  3|INERTIAL) GNC_MODE=INERTIAL; GNC_RAW=3 ;;
  *) echo "ERROR: invalid MODE '${MODE}'; use 0|PASSIVE, 1|BDOT, 2|SUNSAFE or 3|INERTIAL" >&2; exit 1 ;;
esac

URL="${PROTOCOL}://${SERVER}:${PORT}/api/processors/${INSTANCE}/${PROCESSOR}/commands${COMMAND}"
# dryRun makes Yamcs validate and encode the command without releasing it to any link
BODY="{\"args\": {\"GNC_MODE\": \"${GNC_MODE}\"}, \"dryRun\": ${DRY_RUN}}"

echo
if [ "${DRY_RUN}" = true ]; then
  echo "[dry run] Validating ${COMMAND} with GNC_MODE=${GNC_MODE} (MODE=${MODE}); Yamcs will not send it"
else
  echo "Issuing ${COMMAND} with GNC_MODE=${GNC_MODE} (MODE=${MODE})"
fi
echo "  POST ${URL}"
echo "  ${BODY}"
echo

# Telecommand link the command goes out on; its dataOutCount should rise by 1 per command sent.
# (It counts commands Yamcs sent, not delivery: UDP has no acknowledgement.)
TC_LINK=radio-out
LINK_URL="${PROTOCOL}://${SERVER}:${PORT}/api/links/${INSTANCE}/${TC_LINK}"
tc_count() { curl -k -fsS "${LINK_URL}" | jq -r '.dataOutCount // 0'; }

if [ "${DRY_RUN}" != true ]; then
  command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required to verify ${TC_LINK}" >&2; exit 1; }
  TC_BEFORE=$(tc_count) || { echo "ERROR: cannot read ${TC_LINK} count from ${LINK_URL}" >&2; exit 1; }
fi

# -f: fail on HTTP errors; -sS: quiet but show errors
RESPONSE=$(curl -k -fsS -X POST -H "Content-Type: application/json" -d "${BODY}" "${URL}") || {
  echo "ERROR: Yamcs rejected or did not receive the command (see above)" >&2
  exit 1
}

if command -v jq >/dev/null 2>&1; then
  LABEL=$([ "${DRY_RUN}" = true ] && echo "Validated (not sent)" || echo "Issued")
  echo "${RESPONSE}" | jq -r --arg l "${LABEL}" '"\($l): \(.commandName // "?") id=\(.id // "?") binary=\(.binary // "?")"'
else
  echo "${RESPONSE}"
fi

[ "${DRY_RUN}" = true ] && exit 0

# Verify the command went out: wait up to 5 s for the TC link count to increase
for _ in 1 2 3 4 5 6 7 8 9 10; do
  TC_AFTER=$(tc_count) || TC_AFTER=${TC_BEFORE}
  [ "${TC_AFTER}" -gt "${TC_BEFORE}" ] && break
  sleep 0.5
done

echo "${TC_LINK} dataOutCount: ${TC_BEFORE} -> ${TC_AFTER} (+$(( TC_AFTER - TC_BEFORE )))"
if [ "${TC_AFTER}" -gt "${TC_BEFORE}" ]; then
  echo "OK: command sent on ${TC_LINK} (delivery: FSW should log \"Changed mode to: ${GNC_RAW}\" and MODE telemetry should read ${GNC_MODE})"
else
  echo "FAILED: ${TC_LINK} count did not increase; the command did not go out on ${TC_LINK} (link disabled? routed elsewhere?)" >&2
  exit 1
fi

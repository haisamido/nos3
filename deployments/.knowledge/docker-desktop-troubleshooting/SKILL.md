---
name: docker-desktop-troubleshooting
description: When task docker:up looks stuck or pulls fail on Docker Desktop for Mac - telling a hung daemon from a slow build or flaky network, and the fixes that worked.
---

# Docker Desktop troubleshooting

`build` and most tasks are `silent: true`, so a long step prints nothing. First find out what is
actually running:
```bash
ps -axo pid,etime,command | grep -E 'docker (pull|compose|build)|task ' | grep -v grep
docker buildx history ls            # which image build is Running, and for how long
```

## Hung daemon (seen 2026-11-05)

Symptom: `task docker:up` sits after `set-permissions`; `docker pull ubuntu:25.04` never returns.
Test: even local calls hang - `docker image inspect ...` or `docker version` with no Server
answer - while `curl https://registry-1.docker.io/v2/` returns 401 quickly (network fine).
Fix: restart Docker Desktop (whale menu > Restart, or `osascript -e 'quit app "Docker"' && open -a Docker`).
Backend had been up ~29 h after a 13-min build; VM has 8 GiB RAM - raise it if it recurs.

## Pull fails with EOF (seen 2026-12)

`failed to fetch anonymous token: Get "https://auth.docker.io/token?...": EOF`.
The daemon pulls through Docker Desktop's proxy `http.docker.internal:3128` (`docker info`).
If `curl` to `auth.docker.io` from the host works, it was transient: re-run. If it repeats,
restart Docker Desktop; suspect VPN/firewall. Quick check before `task docker:up`:
`docker pull docker.io/library/ubuntu:25.04`.

## Slow, not stuck

The 42 image's Julia step can take 10-20+ min on this network; see `fortytwo-vnc-image`.

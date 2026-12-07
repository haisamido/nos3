# deployments/.knowledge

Hard-won operational knowledge for the NOS3 container deployment in `deployments/`:
why things broke, how they were diagnosed, and what to check next time.
Each topic is a folder with a `SKILL.md` (frontmatter `name` + `description`, then the content),
so the files can be read by people or loaded as skills.

| Topic | Use it when |
|---|---|
| [image-provenance-and-pinning](image-provenance-and-pinning/SKILL.md) | A build breaks with no local change, you need to know where an image/source comes from, or which apps a spacecraft config compiles vs loads |
| [upstream-nos3-merge](upstream-nos3-merge/SKILL.md) | Merging `nasa/nos3` releases into this fork, or moving `NOS3_GIT_COMMIT` to a new release |
| [radio-cryptolib-link](radio-cryptolib-link/SKILL.md) | YAMCS `radio-in` stays at 0, all link counts freeze together, commands do nothing, or the radio/cryptolib container misbehaves |
| [yamcs-mdb-source](yamcs-mdb-source/SKILL.md) | YAMCS decodes telemetry wrongly, or command/telemetry definitions seem out of date |
| [openmct-staleness-error](openmct-staleness-error/SKILL.md) | Open MCT shows `Cannot read properties of undefined (reading 'stalenessUtils')` |
| [fortytwo-vnc-image](fortytwo-vnc-image/SKILL.md) | Changing the 42 image, its noVNC defaults, or the build takes very long (Julia) |
| [docker-desktop-troubleshooting](docker-desktop-troubleshooting/SKILL.md) | `task docker:up` appears stuck, or pulls fail with `EOF` / auth errors |

Conventions:
- State facts with the evidence (file, commit, command) so they can be re-checked; mark anything unverified.
- Use absolute dates. Commits referenced are in this repo unless prefixed (e.g. `nasa/nos3@1dadc685`).
- Update a topic when its facts change rather than adding a new one.

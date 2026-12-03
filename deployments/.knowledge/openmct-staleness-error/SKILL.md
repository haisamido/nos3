---
name: openmct-staleness-error
description: The Open MCT "Cannot read properties of undefined (reading 'stalenessUtils')" error in list views - upstream race in staleness-mixin.js, affected versions, and the proposed build-time patch.
---

# Open MCT `stalenessUtils` error

## Symptom

Error banner, typically in list view (e.g. `.../SIM_42_TRUTH_DATA~BVB_1?...&view=list-view`):
```
TypeError: Cannot read properties of undefined (reading 'stalenessUtils')
    at Proxy.handleStalenessResponse (.../openmct.js)
    at Proxy.requestStaleness (...)
```

## Cause (upstream bug, not config)

`src/ui/mixins/staleness-mixin.js`: `requestStaleness()` awaits `openmct.telemetry.isStale()`;
if the view unsubscribes meanwhile, `triggerUnsubscribeFromStaleness()` deletes
`this.stalenessSubscription[id]`, and `handleStalenessResponse()` then dereferences
`this.stalenessSubscription[id].stalenessUtils` unguarded. List views re-render rows often, so they
hit it. Likely cosmetic (telemetry keeps updating); not verified in the UI.

- Present in `nasa/openmct` v4.2.0, v4.3.0 and master (image had 4.3.1, `e09bfaf`, 2026-10-06).
  Absent in v4.1.1. Pinning a release does not avoid it.
- The image gets Open MCT via `openmct-yamcs`'s `build:example:master` (clones `nasa/openmct`
  master at build time - a moving ref).

## Proposed fix (not applied)

In `services/openmct/Containerfile`, replace `npm run build:example:master` with explicit steps
and patch before building:
```dockerfile
RUN rm -rf node_modules/openmct && \
    git clone https://github.com/nasa/openmct.git --branch ${OPENMCT_CORE_REF:-master} --depth 1 node_modules/openmct && \
    sed -i 's/this.stalenessSubscription\[id\].stalenessUtils.shouldUpdateStaleness(/this.stalenessSubscription[id]?.stalenessUtils?.shouldUpdateStaleness(/' \
      node_modules/openmct/src/ui/mixins/staleness-mixin.js && \
    grep -q 'stalenessSubscription\[id\]?.stalenessUtils?' node_modules/openmct/src/ui/mixins/staleness-mixin.js && \
    (cd node_modules/openmct && npm ci) && \
    npm --prefix node_modules/openmct run build:prod
```
Optionally pin `OPENMCT_CORE_REF=v4.3.1`. Worth reporting upstream.

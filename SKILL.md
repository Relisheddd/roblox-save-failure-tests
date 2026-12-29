---
name: roblox-save-failure-tests
description: Test Roblox DataStore save failures, retry ordering, lost write responses, stale saves, session locks, and default data overwrites with a local Luau replay harness.
---

# Roblox DataStore save failure replay

Use this when a Roblox game's saves fail intermittently, you worry an old retry can overwrite new progress, or a load outage might save defaults over a real profile.

## Workflow
1. Ask which player-data loader/saver and profile module are in scope. Inspect the user's actual code, data shape, and session ownership logic.
2. Map the code's real load status, revision/version mechanism, DataStore calls, retry queue, and save eligibility. Do not assume a default profile means a successful load.
3. Check the linked Creator Hub guidance. Flag that failed writes can have unknown outcomes and retries must remain ordered per key; distinguish the local harness from Roblox service behavior.
4. Present a short findings list and proposed tests/refactor seam. Ask before editing any project files; do not silently replace a data system.
5. If approved, put an adapter around the user's actual load/save functions; do not test only this package's replay helper. Invoke the user's own functions in the test and assert no write after a failed load, stale replay rejection, and whatever ordering/session-lock invariants the project actually implements.
6. Include a buggy project fixture whose load outage writes defaults and prove the assertion fails, plus a corrected fixture that passes. Then test transient errors and exhausted attempts, write-committed/response-lost reconciliation, stale retry versus newer revision, per-key order, invalid stored values, and session handoff if the project has ownership tokens.
7. The package helper is a simplified synchronous model, not a DataStore wrapper. Real `UpdateAsync` callbacks cannot yield and may be invoked again after a conflicting write; keep them side-effect-free and test repeated invocation in the project adapter. Do not claim its fake adapter reproduces Roblox caching, retries, callback scheduling, or live storage.
8. Run `luau <test-file>`; report exact command, pass/fail output, and any generated files. Never say Studio or live DataStore behavior was tested unless it was.
9. State unresolved platform risks: throttling, cache, serialization, scheduling, cross-server races, and exact session-lock semantics need project/live verification.

## Bundled adapter contract
`scripts/save_failure_replay.luau` uses injected `getAsync(store,key,true)` where the final boolean is a **test-adapter flag**, not a Roblox API argument; it means “request a fresh backend read.” A real adapter must translate that flag to `DataStore:GetAsync(key, options)` with an actual `DataStoreGetOptions` instance whose `UseCache` property is `false` (for example, `local options = Instance.new("DataStoreGetOptions"); options.UseCache = false`). Never pass the boolean directly to `GetAsync`. The write adapter models `UpdateAsync(store,key,transform)`; this is a deterministic model, not a drop-in DataStore wrapper. Snapshots carry an increasing safe integer `revision`; project-specific session locking must be modeled from the user's actual code.

## Official references
- DataStore best practices: https://create.roblox.com/docs/cloud-services/data-stores/best-practices
- Player data and purchasing: https://create.roblox.com/docs/cloud-services/data-stores/player-data-purchasing
- Errors and limits: https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits

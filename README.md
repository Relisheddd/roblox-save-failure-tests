# Roblox Save Failure Tests

A local deterministic Luau replay helper for load/save failures, ordered retries, unknown write outcomes, stale revisions, and session ownership conflicts.

## Who it's for
Coding-agent users with a Roblox player-data system who need to test failure scenarios without depending on a live outage or Roblox Studio session.

## Install
Keep the complete skill folder (`SKILL.md`, `scripts/`, and `tests/`) in the skills location supported by your coding agent. Copy the module and tests into your game repository only after reviewing and approving that change.

## Example prompts
- “Inspect my DataStore save path for an old retry overwriting a newer profile. Report first; don't edit unless I approve.”
- “Generate local tests around my own load/save module for load failures and unknown write outcomes.”
- “Replay a failed profile load and verify my defaults can never be saved as a loaded player.”

## Limits
The package replay helper's tests exercise the helper, not a game's implementation. Applying the skill requires a test that calls the user's own load/save functions, demonstrates the failed-load/default-overwrite bug on a buggy fixture, and passes with corrected project code. The adapter is a synchronous plain-Luau model; it does not reproduce Roblox throttling, caches, metadata, serialization, budgets, task scheduling, or cross-server atomicity. Its `getAsync(store,key,true)` uses `true` only as a fake-adapter “fresh read” flag. A real `DataStore:GetAsync` requires a `DataStoreGetOptions` instance with `UseCache = false`; do not pass the boolean to the Roblox API. Real `UpdateAsync` callbacks cannot yield and may be called again after conflicts; keep them side-effect-free. Revision checks/session IDs are only models; adapt them to the code in your game. Passing local tests is not production reliability certification. No Studio testing is included.

## Roblox Creator Hub docs
- DataStore best practices: https://create.roblox.com/docs/cloud-services/data-stores/best-practices
- Player data and purchasing: https://create.roblox.com/docs/cloud-services/data-stores/player-data-purchasing
- DataStore errors and limits: https://create.roblox.com/docs/cloud-services/data-stores/error-codes-and-limits

Run bundled checks from `tests/` with `luau test.luau`.

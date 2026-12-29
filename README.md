# roblox-game-seed

One-shot dumper for a Roblox game, run from an executor (Delta / ARC / Solara ...). It builds a seed: executor info, DataModel tree, client script sources/bytecode, and RemoteEvent/RemoteFunction traffic. The seed is then replayed offline in **Lune** to test script logic without touching the live client.

## Files

| File | Role |
|---|---|
| `Dump.luau` | in-game one-shot dumper. Writes `exec_dump.txt`, `datamodel_map.txt`, `scripts_dump/`, `remote_log.txt`, `dump_manifest.txt` to the executor workspace. Leaves remote hooks connected and keeps appending traffic to `remote_log.txt` while you play. |
| `seed-harness/` (Lune project, next) | loads the seed, rebuilds the DataModel, stubs remotes from the captured traffic |

## Run (in game)

1. Join the game. Optionally walk to the target area first so the client streams it in.
2. Paste `Dump.luau` into the executor and run.
3. Wait for `== DONE ==`. Output files appear in the executor's workspace folder (commonly the app's files dir, e.g. `.../Delta/workspace/` or the executor's `workspace/`).
4. Play as normal: every RemoteEvent/RemoteFunction call (in and out) is appended live to `remote_log.txt` as it happens.
5. Pull the files off the phone: copy `scripts_dump/` + the `.txt` files.

Optional: pass a mode string — `Dump.luau("all")` is the default. `Dump.luau("map")` skips script dumping and only writes `datamodel_map.txt`.

## Outputs

- `exec_dump.txt` — executor identity, services present, getgenv/getrenv diff, globals, gc/module counts, place ids, StreamingEnabled.
- `datamodel_map.txt` — indented `ClassName "Name" [flags]` tree, flags: `pos`, `size`, `humanoid`, `prompt`, `src=Nb`, `disabled`, `attrs{...}`. Capped at 12000 nodes / 20s.
- `scripts_dump/NNN_<name>.luau` — decompiled source when the executor has a decompiler; otherwise `.luauc` bytecode or `.luau` source. `scripts_dump/_index.txt` lists tag (decompiled/bytecode/source/failed), class, full path, size.
- `remote_log.txt` — live, append-only traffic log. One line per call: `[+time] [kind] FullPath args`. Kinds: `->event` FireServer, `<-event` OnClientEvent, `->func` InvokeServer, `<-func` / `<-func ERR` result. Grows while you play; if the executor lacks `appendfile`, lines only go to console.
- `dump_manifest.txt` — what was collected, how long it took, whether appendfile is available.

## What it cannot get

Server-side scripts (ServerScript/ModuleScript server copy) are not replicated to the client. `scripts_dump` covers what the client sees: LocalScripts, ReplicatedStorage/StarterPlayer copies, modules that replicated. Server logic must be inferred from `RemoteEvent`/RemoteFunction traffic captured by the hooks, or from a leaked `.rbxl`.

## Notes

- The remote hooks stay alive after the script returns; that is intended so you can play and capture traffic.
- Remotes spawned during play (streaming, new rooms) get `OnClientEvent` listeners via `game.DescendantAdded`; outbound calls go through one `__namecall` hook so no per-remote wrapping is needed.
- If the executor has no `decompile`, the dump falls back to bytecode — decompile it offline with `luau-decompile`/`unluau`.

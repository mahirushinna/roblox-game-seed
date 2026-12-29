# roblox-game-seed

One-shot dumper for a Roblox game, run from an executor (Arceus X / Delta / ARC / Solara ...). It builds a seed: executor info, DataModel tree, client script sources/bytecode, and RemoteEvent/RemoteFunction traffic. The seed is then replayed offline in **Lune** to test script logic without touching the live client.

## Files

| File | Role |
|---|---|
| `Dump.luau` | in-game one-shot dumper. Writes `exec_dump.txt`, `datamodel_map.txt`, `scripts_dump/`, `remote_log.txt`, `dump_manifest.txt`, `dump_progress.txt` to the executor workspace. Leaves remote hooks connected and keeps appending traffic to `remote_log.txt` while you play. |
| `Tape.luau` | session tape recorder, run after Dump. Writes `session_tape.txt`: state timeline (hp/pos/backpack/leaderstats/attributes/UI), remote traffic (in/out), and markers. |
| `hooklib.luau` | shared safe `__namecall` hook helper. Loaded by Dump/Tape at runtime (fetched from this repo, cached in `seed_libs/hooklib.luau`). |
| `Probe.luau` | safe diagnostics: executor globals, method access, hook passthrough test. Writes `probe.txt`. Run it first if a script misbehaves. |
| `seed-harness/` (Lune project, next) | loads the seed, rebuilds the DataModel, stubs remotes from the captured traffic |

## Run (in game)

1. Join the game. Optionally walk to the target area first so the client streams it in.
2. Paste `Dump.luau` into the executor and run.
3. Wait for `== DONE ==`. Output files appear in the executor's workspace folder (Arceus X: `/storage/emulated/0/Arceus X/Workspace`).
4. Play as normal: every RemoteEvent/RemoteFunction call (in and out) is buffered and flushed to `remote_log.txt` every ~0.35s.
5. Pull the files off the phone: copy `scripts_dump/` + the `.txt` files.

Modes: `Dump.luau("all")` default; `Dump.luau("map")` only writes `datamodel_map.txt`.
Tune caps: `Dump.luau({ maxNodes = 6000, mapSeconds = 30, maxScripts = 200, scriptsSeconds = 30 })`.

## Staying responsive

v3 runs in slices: the tree walk yields every ~30ms, the script dump yields after each script, and both passes have wall-clock budgets (default 45s each) plus node/script caps. `dump_progress.txt` shows the current stage. Remote traffic is buffered in memory and flushed by a background `task.spawn` loop (flush on script exit too), so a busy FireServer stream never blocks the game.

After it finishes, `getgenv().SeedDump` gives you `flush()` and `scan(maxNodes, seconds)` (writes `datamodel_map_2.txt`) if you want to rescan a newly streamed area.

## Outputs

- `exec_dump.txt` — executor identity, services present, getgenv/getrenv diff, globals, gc/module counts, place ids, StreamingEnabled.
- `datamodel_map.txt` — indented `ClassName "Name" [flags]` tree, flags: `pos`, `size`, `humanoid`, `prompt`, `src=Nb`, `disabled`, `attrs{...}`. Capped by `maxNodes` / `mapSeconds`; a truncation line is appended if hit.
- `scripts_dump/NNN_<name>.luau` — decompiled source when the executor has a decompiler; otherwise `.luauc` bytecode or `.luau` source. `scripts_dump/_index.txt` lists tag (decompiled/bytecode/source/failed), class, full path, size.
- `remote_log.txt` — live, append-only traffic log. One line per call: `[+time] [kind] FullPath args`. Kinds: `->event` FireServer, `<-event` OnClientEvent, `->func` InvokeServer, `<-func` / `<-func ERR` result. Flushed every ~0.35s; falls back to `readfile`+`writefile` if the executor lacks `appendfile`.
- `dump_progress.txt` — last stage/progress line.
- `dump_manifest.txt` — what was collected, how long it took, whether appendfile is available.

## What it cannot get

Server-side scripts (ServerScript/ModuleScript server copy) are not replicated to the client. `scripts_dump` covers what the client sees: LocalScripts, ReplicatedStorage/StarterPlayer copies, modules that replicated. Server logic must be inferred from `RemoteEvent`/RemoteFunction traffic captured by the hooks, or from a leaked `.rbxl`.

## Notes

- The remote hooks stay alive after the script returns; that is intended so you can play and capture traffic.
- Remotes spawned during play (streaming, new rooms) get `OnClientEvent` listeners via `game.DescendantAdded`; outbound calls go through one `__namecall` hook that looks up a `remoteSet` table.
- If the executor has no `decompile`, the dump falls back to bytecode — decompile it offline with `luau-decompile`/`unluau`.

## Frozen game on Arceus X: cause and fix

Symptom seen on Arceus X (2026-12-29): after running Tape, the game froze and the tape filled with
`STATE ERR attempt to call a nil value`, while remote lines showed `?` instead of a path.

Cause: on that Arceus X build `hookmetamethod(game, "__namecall", ...)` installs the callback but
returns `nil` as the original function. The callback then calls `oldNamecall(self, ...)` = nil, so
every method call on every Instance throws — the whole game stalls. The old Dump/Tape code installed
that hook without verifying or rolling back.

Fix: both scripts now use `hooklib.luau`, which
- reads `getrawmetatable(game).__namecall` directly and keeps the original reference;
- falls back to `hookmetamethod` only to read `old`, and aborts without writing a hook if `old` is not a function;
- guards against re-entrancy;
- verifies with `game:GetService("Players")` after installing, and restores the original `__namecall` if anything fails.

Run `Probe.luau` first to see what the executor returns for `hookmetamethod` / `getnamecallmethod`,
and whether the passthrough hook keeps method calls alive.

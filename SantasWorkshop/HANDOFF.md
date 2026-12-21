# HANDOFF: Santa's Workshop Tycoon (Roblox). Read this first.

You are the LEAD of an AI game team building **Santa's Workshop Tycoon**. M1 (cloud, no Studio) was done in a cloud session on 2026-12-20. M2 happens on the owner's PC with Roblox Studio and the Studio MCP.

## Where things are
- **Repo:** `pallekoder/cv`, branch `claude/lucid-ritchie-4hgvjy`, folder `SantasWorkshop/`.
- **PC copy:** clone or pull it, then copy `SantasWorkshop/` to `C:\Users\mavie\Desktop\RobloxProjects\NyTEST\SantasWorkshop\` (the same layout as the other games).
- **Map of the folder:**
  - `design/GAME_DESIGN.md`: the game. `design/ECONOMY.md`: numbers.
  - `CONTRACT.md`: team rules, ownership, asset and code contracts.
  - `TRACKER.md`: status, requests, QA backlog.
  - `src/`: all Luau, using Rojo conventions. `.server.luau` = Script, `.client.luau` = LocalScript, plain `.luau` = ModuleScript, no init files.
  - `default.project.json` with `tools/build.sh` builds `SantasWorkshop.rbxlx`, a ready place file with every script.
  - `art3d/lib/swt3d.py` is the Blender kit. `art3d/sets/*.py` are the set scripts. `export/<Set>.fbx` + `.json` manifest + `renders/<Set>/`.
  - `tools/manifest_to_luau.py`: `export/*.json` → `src/ReplicatedStorage/Shared/Config/Art/*.luau`.
  - `reports/<role>.md`: each agent's last report.
  - `qa/`: sim, tests, reviews.

## Read in this order
1. This file.
2. `TRACKER.md`, the status and the NOT-tested list.
3. `CONTRACT.md`.
4. `design/GAME_DESIGN.md`.
5. `reports/*.md`.

## How the game is built (important for M2)
- **Everything is built at runtime by the server.** WorldService builds the map, plots and lighting. BuildService builds whatever a pad buys. The place itself only needs the scripts and `ReplicatedStorage.Assets`.
- **Meshes:** `AssetLib.spawn(set, model)` uses `ReplicatedStorage.Assets[set][model]` if it exists. Otherwise it builds a coloured-Part placeholder from the manifest. **So the game already runs with no meshes imported:** it looks blocky, but every anchor, rig and tint works the same.
- **Importing meshes** replaces the placeholders with the real art. No code change is needed.

## M2 steps (on the PC)
1. **Studio and MCP.** Open Studio and check the `Roblox_Studio` MCP with `list_roblox_studios`. Create the place from `SantasWorkshop.rbxlx`, or from an **empty** place (not the Baseplate template). Keep Workspace.StreamingEnabled **off**: the project file sets it, and the map is small. In Game Settings → Security, turn on Studio Access to API Services so DataStore can be tested.
2. **Scripts.** Either open `SantasWorkshop.rbxlx` (run `tools/build.sh` first if it's missing) and save it as the place, or copy `tools/studio.py` from `CarTycoon/tools/`, set `PLACE`, and `push`. studio.py must map `.client.luau` → LocalScript; check this, since earlier projects only had `.server.luau`. Keep LF endings.
3. **Playtest with placeholders first**, using `start_stop_play` and `screen_capture`. The goal is the whole loop working before any upload. Use the P0 checklist in TRACKER.md.
4. **Import meshes**, one set at a time (Toys, Decor, Machines, Characters, Workshop, Outdoor). **Ask the owner before every upload.**
   - Upload `export/<Set>.fbx`. Use the Open Cloud path that CarTycoon's `tools/import_set.py` uses, or Studio's File → Import 3D with "Scale unit: Stud".
   - Insert the imported model into Workspace.
   - With `execute_luau`, run a runtime Script (the `require` in execute_luau is a separate VM; use the LeadProbe trick) that calls `AssetLib.rebuildFromImport(workspace.<Imported>, "<Set>")`. It matches parts by name, fixes scale and axes from the manifest, writes `ReplicatedStorage.Assets.<Set>`, and prints the residual (it should be about 0). Then delete the imported model.
   - Screenshot each set in game and compare it with `export/renders/<Set>/_sheet.png`.
5. **Sounds.** Fill `src/ReplicatedStorage/Shared/Sounds.luau` from the Creator Store (`insert_asset` / toolbox). Volume about 0.3. Code skips empty ids.
6. **Full playtest** from an empty plot to the ending. Fix, then `save_place`.
7. **Publish** only when the owner says so. No monetization until the game is fun.

## Team
Same principle as the earlier games: a Lead plus persistent role agents (Agent tool, `run_in_background: true`, `general-purpose`), woken with SendMessage. Spawn each with its role and "read HANDOFF.md, CONTRACT.md and reports/<role>.md first".

Roles:
- economy: sim, Catalog, Value
- systems: core services, Layout, AssetLib, Net
- gameplay: stations, elves, ending, interaction
- ui: HUD, guide, pads, upgrade panel
- artist-props: Toys, Decor
- artist-machines: Machines
- artist-characters: Characters
- artist-buildings: Workshop, Outdoor
- critic: honest reviews; "does this look AI-made?"

Rules:
- Agents don't playtest, save or upload. The Lead does.
- Every claim is labelled FACT, CALC or OPINION. Never accept an agent's "yes" without facts.

## Tools and rules (learned on earlier games)
- Write LF endings, never CRLF. A script's source must stay under 200k characters.
- Push scripts only while Studio is NOT in play mode, and never pull while `src` is ahead.
- `studio_id` changes when Studio restarts.
- `screen_capture` leaves out AlwaysOnTop BillboardGuis.
- `user_mouse_input` needs a `moveTo` in every call. ProximityPrompts need real key events, which is why this game uses ClickDetectors and taps.
- DataStore is off in Studio unless API access is on.
- Shutdown routine, only with the owner's explicit permission: `save_place`, `close_place`, a push notification, then `shutdown /s /t 60`.

## Owner-only tasks still open
- Approve the mesh uploads (Open Cloud).
- Publish.

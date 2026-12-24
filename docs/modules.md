# WarLegendRaidTool — module details (for coding agents)

Read only the part about the file you are changing. The rules that always apply stay in
`WarLegendRaidTool/AGENTS.md`; this file holds the detail behind them. Not shipped (outside the three addon folders).

## The two load-on-demand addons
- **Raid addon** `WarLegendRaidTool_Raid` (RaidGroups, LootCouncil, RaidBuffs, ReadyCheck, Checklist, WhoPulled, RaidInspect,
  AuraTracker, RaidCooldowns, Readiness), like BigWigs zone modules, listed in ITS `.toc`. `Core.lua` loads it (`W.LoadRaid`)
  in a group, in a dungeon / raid, with Aura Tracking on, when `/wl` opens, or when one of its addon messages arrives
  (prefixes listed in `lodPrefix`: a new prefix goes there too). In that addon `W.OnReady` runs after the whole file is
  loaded, `W.On` handlers for login / entering world are replayed once.
- **PvP addon** `WarLegendRaidTool_PvP` (battleground enemy / ally frames, BattleGroundEnemies cleaned up), loaded on demand
  by `PvP.lua` (`W.LoadPvP`) in a battleground or when its tab opens. `Modules/Dispel.lua`: ally frames show what MY class
  can dispel and give; `Modules/CrowdControl.lua`: the CC on the class icon. Both use `Modules/NativeAuras.lua`: Blizzard's
  `CreateFrame("AuraContainer")` (Forever 12.1 aura system) shows the auras itself, also the secret ones.
  Trinket / DR tracking is NOT possible in battlegrounds (the client hides that data there).
  LibStub and CallbackHandler come from the main addon's `Libs/` (one copy for the four addons, `Libs/README.txt`); a
  library added for several addons goes there, in the main `.toc`. A library only this addon uses stays in its own
  `Libs/` (its `.toc`), so it costs nothing until the addon loads: LibRangeCheck-3.0 (39, Forever spell lists; it reads
  the spellbook again at every `SPELLS_CHANGED` and keeps a 5 s ticker). Range: the game's own checks first
  (`WarLegendPvP.GameRangeCheck`), LibRangeCheck when they give no answer.
  Work per frame (Alterac, 80 buttons): no OnUpdate per button. `WarLegendPvP.Spread(parent, period, getList, fn)` (`Main.lua`)
  runs fn for each item every `period` s from ONE OnUpdate that spreads the items over the frames (round robin): the range /
  `UpdateAll` of each side's buttons (`Mainframe.lua`, 0.2 s in combat, 0.4 s out of combat), the ally power read
  (`Power.lua`, 0.25 s), the dispel type symbols (`NativeAuras.lua`, 0.5 s: the container's frames have no event).
  `GROUP_ROSTER_UPDATE` is not read outside a battleground / the test mode (`PLAYER_ENTERING_WORLD` in a battleground and
  `EnableTestMode` read it with `force`); in a battleground a burst is read at once, then once more 0.2 s later at most, and
  a read that finds the same members in the same places rebuilds nothing (`ReadRosterFields`, `lastRoster`).
  `UPDATE_BATTLEFIELD_SCORE` (asked every 2 s, every 6 s after 3 unchanged boards: `ScoreboardSeen`, back to 2 s when the raid
  changes or at a loading screen) rebuilds nothing when the scoreboard holds the same players (name, side, class, race, spec;
  secret values never compared); `lastScoreboard` is cleared at each loading screen. The player sort reads the role order
  once per setting (`RoleOrder`), `FindPlayerInSource` uses an index per source update. `RoleInspect.lua`: the role when
  the game gives none (Forever): allies of a class with a healing or tank tree are inspected in the battleground (out of
  combat, in inspect range, one `NotifyInspect` per 2 s, not during the player's own inspect), main tree by name then by
  place = HEALER / TANK kept by GUID for the match (`InspectedRole`, asked by `RoleOfUnit`), then one forced roster read. `ButtonPositioning` anchors a button
  only when its place changed and sets up 4 buttons a frame (the first scoreboard makes 40; the next ones on the next frame,
  or after the fight); `SetUpBindings` writes only the macros that changed. `GetPlayerbuttonByUnitID`: an NPC is not looked up
  by name (`NotAPlayer`), an enemy's target looks among the allies first. `Dispel`: a read fills the same lists for every
  button (`ReadUnit`), `f:Draw` copies them only when what it shows changes; the scan of the buffs stops once they are all
  found; with the client's containers only a missing buff is read here, 1 s after the aura change (0.2 s without them).

## Guild-side modules (personal only, no addon messages)
`Guild.lua` (inactive, professions synced, recruitment), `Roster.lua` (trials by rank, `/wl trials`; the dates of a rank
are put aside in `db.trialsOf` when another trial rank is picked, `db.trialsRank` says whose `db.trials` holds), `GuildBank.lua`
(stock of MY account's characters at the bank rank, read from `Alts.lua`, `/wl bank`), `BGStats.lua` (my guild premades,
players, fastest wins per battleground, `/wl bg`). Roster, GuildBank and BGStats send nothing: the user chose that; do not
add guild sync to them without being asked.

## Modules taken from Sashoof's WarLegend v3 addon (rewritten here, they DO send to the GUILD)
The inviter's GUID of `PARTY_INVITE_REQUEST` is read with `W.InviteGUID(...)` (by its form, never by its place: build 70888
moved it).
`Layers.lua` (`WLRT_LAYER`: creature GUID zone part, two creatures within 30 s confirm, the number shown is the zone part itself, the game's layer number, same on every computer; Blizzard's `SHARD_TRANSFER` restarts the detection, `SHARD_TRANSFER_IMMINENT` (joining or leaving a group: no move before the countdown ends or Refresh Now) shows the countdown, one chat line, and a "Change layer now" button = `C_PlayerInteractionManager.ShardTransferConfirm` on click, not in combat), Invite button (whisper once / 60 s + InviteUnit; refused in combat / instance, if grouped, if same layer or zone, reading > 5 min), Ask LayerSwap hosts button (Forever, on click, out of a group and of combat, layer known, one per 30 s, 15 s after a search that found nobody or got no answer: one `C_FriendList.SendWho` (HasRestrictions: in the click) on the zone's map (`uiMapIDs`, climbed to the Zone map type, as LayerSwap compares it; every class, then one class a search from LayerSwap's list while the last every-class search of that zone was full, 50 of 50+) with `SetWhoToUi(true)` until the answer; `WHO_LIST_UPDATE` (handler on only while the search waits) takes the players of my zone, not me, the hosts of the book first, 40 at most; then LayerSwap 1.14.10's request `inv layer <LS zoneMap not myLayer x,y>` (x,y: `C_Map.GetPlayerMapPosition` on the zone map, percent, one decimal, left out when unreadable) on prefix `LayerSwap`, WHISPER, 8 at once then one a second, the client's throttle respected; stops on an invite, a group, a zone or layer change (also a new layer read during the rounds), the module switched off, or a second click. Answers: TRUST `LayerSwap = "ask"` in `Core.lua` + `W.AskGate`: a WHISPER only, from a stranger too, only while the ask is past its search and only from a player it went to; `heard <me>|layer|zone|h/-` (120 bytes max, split on `|`, 4 fields, anchored patterns) and `same`, counted for the status ("N heard, M hosting on another layer"), the end message says which case; hosts (`h`, `same`) in the book `db.lsHosts` (W.Key -> time(), data not option, 7 days, 150 max, pruned at login); an invite from a host that said `same` is named. Leave this group (same place as Change layer now): a group joined within 2 min of an invite seen during the ask (cleared by `PARTY_INVITE_CANCEL`), the inviter in it 15 s later (its `inviterGUID`, else its name), no countdown (`moveAt`) 15 s after joining, not leader: `C_PartyInfo.LeaveParty` on click, hidden during the countdown (leaving then cancels the move); nothing invites / accepts / leaves by itself; Blizzard's who list opens (LFGWhoListMixin) and is left alone; smoke sections 8 (trust "ask") and 14),
`Classes.lua` (`WLRT_PROFILE`: my role / spec / availability; `W.MyRole()`; class leaders in `TABLE_FIELDS`),
`Minotaure.lua` (`WLRT_MINO`: 28-day UTC seasons from 1791763200, fixed rules 5 / 30 / 200 a day, peers shown as declared).
Each answers a `"?"` request, throttled. `DangerAlert.lua` keeps the enemy players seen (`db.seen`, 200 at most, personal).
Its enemy player frames (open world) are light rows of its own, not the PvP addon (never loaded for them): one per GUID,
fed by nameplate / target / focus / mouseover events, no periodic nameplate scan (the plates on screen are read once
each time the options are applied: `Apply`, no sound and no log line then). The click buttons are secure, anchored to the
holder (never to the rows), changed out of combat only; in combat a clickable row stays (grey) until the combat ends.
`Overlap.lua`: `autoInvite` is covered by WarLegend v3 while its `WarLegendDB.config.invite.mode` is not "off".
The "WL v3" styles (`wl3`, `wl3red`, `wl3gold`, `wl3violet`, `wl3mono`) share the `wl3` palette in `Core.lua`.

`Leveling.lua` (`WLRT_LVL`, Guild > Members, on by default; idea from GroupGains, Cohort Gaming, no licence: nothing copied): guild members
online within N levels of mine from the roster (`W.GuildMembers()` now keeps `zone`), my zone first, the layer through `W.GuildLayer(full)`
(Layers, fresh readings only). One GUILD message `1^looking^grouped^level^zone` when my state changes (group, zone while looking,
level), at most once a minute, every 5 min while "looking" is ticked; a `"?"` request on tab open (1 / min), answered spread over 1-9 s,
one answer a minute. Received: 100 bytes at most, anchored fields, 500 senders kept 15 min. Invite = `InviteUnit` on the click (not in
combat, not grouped with him, leader / assistant when grouped); Whisper = `ChatFrame_SendTell` (opens the edit box, sends nothing).
One local chat line per looking member per 30 min, not in instances.

## Settings.lua
- Settings > General: the options of the addon as a whole (minimap button, preload of the raid modules, countdown voice,
  overlap switch). An option that concerns the whole addon goes there, not in a module's panel.
- Settings > Modules: `W.SetModuleOn(key, on)` / `W.IsOff(key)`. Core skips the `W.On`, `W.OnRoster`, `W.OnAddon` handlers
  and the test of that module's FILE, found with `W.Where`; one module per file. A module with its own event frame
  (not `W.On`) checks `W.IsOff("Key")` in its OnEvent. A module that changes a game setting (a CVar: LootSparkles,
  CooldownText, the battleground frames) registers `W.OnModuleSwitch(key, fn, complete)`: `fn(on)` runs on the switch (out
  of combat, else at the end of the fight) to put the player's value back or apply its own again; at login it is not
  called (a profile that switched the module off: the module checks `W.IsOff` itself in `W.OnReady`). `complete = true`
  says the switch is the whole change (LootSparkles, CooldownText: CVars only); for every other module `W.SetModuleOn`
  returns true and sets `W.reloadNeeded`: Settings > Modules shows its "Reload needed" line and Reload button, the
  "Switch it on" page asks to reload (`W.ConfirmReload`). The player's own value is kept in the saved data, out of the profiles (`SKIP_FIELDS` / `SKIP_PATTERN`), and a value the game or
  another addon sets since (`hooksecurefunc` on `SetCVar`) replaces it. Bench: phase "cvars" of `scenario.lua`.
- Settings > Profile: export / import of the options as one text. A profile holds the scalars of every `W.db` key plus the
  option tables listed in `TABLE_FIELDS` there (and `point` / `emphPoint`): a new option saved as a table goes in `TABLE_FIELDS`.
  An imported profile is untrusted: finite numbers up to 1e12, strings up to 20 000, 20 000 entries; its macro lines keep
  only the commands of `MACRO_CMDS` (an allow list: never add a guild, logout, chat or script command to it).
  Since 10/11: an option table is kept only if its shape passes `PLACES` or `CONTENT` (a new table option gets its
  validator there, or it comes in as pasted); a text option is dropped past 1,020 bytes or with a `|` that is not
  doubled (a longer one, typed in a box of more than 255 letters, is listed in `LONG_TEXT`); a top-level key absent
  from `W.db` after `W.LoadRaid()` is not created.
- Received data (addon messages, whispers, pasted strings, the Skyborne public channel) is untrusted: numbers through
  `W.Finite` / `W.Int` (a `tonumber("nan")` passes `<` / `>` tests), lists and tables capped, texts through `W.Plain`, names
  that reach a macro without `[ ] ; ,` or control characters, and a "?" / "Q" request answered once a minute at most.
- Names: on Forever the short name (`W.BaseName`) is only the first name, shared by strangers. Anything that grants
  trust (promotion, auto-accept, leader checks) matches the full name (`W.FullName`, `W.GuildMember`), a short name only
  for the one guild member who has it. Prompts from other players show the sender with `W.Sender` (full name, flags "not in
  guild"); `W.ConfirmRemote` holds one back while a question is open, and its Yes answers only 0.5 s after it shows (`safeAt`:
  it comes up at a moment the sender chooses, in the place of my own Yes: a double click accepted it unread).
- Who a prefix is taken from: `TRUST` in `Core.lua`, checked in `Dispatch` before any handler or buffer and before the raid
  addon is loaded. `INSTANCE_CHAT` is refused for every prefix (nothing of ours sends on it; it is how a battleground's random
  leader reaches us). "guildchan": the guild channel only; "guild": a guild member; "group": my group, a whisper only from a
  group member, never the guild channel; "raid": the same, not in a battleground / arena. The audit log calls a refusal
  `untrusted`. Limiters per sender forget only what is over (`Flooding`, InviteTool's 30 s, the `!sr` window): forgetting
  everyone at N keys let N + 1 senders reset every limit.
- Answers about my character go to the asker alone: Checklist's raid check to a lead of my guild, whispered, up to `MAX_ASKED`
  of an item (the answer is the smaller of what I have and what was asked: above 100 the lead sees "missing" for everyone, no real
  list asks that); Readiness: one line per item and one gold line per check. The vote window (`LC.ShowVote`) is for `S.council` and
  the game's master looter (`LC.IsML`: not always in the council when an assistant started the session); votes still travel
  on the raid channel, so a modified client can read them.

## Interface modules
- `MoveFrames.lua` (`/wl move`): the safe part of MoveAny. It never moves a protected frame (`IsProtected()`), only hooks
  Blizzard's (`HookScript`, `hooksecurefunc`), and works out of combat. No action bars, unit / group frames, buffs or the
  minimap there: EllesmereUI moves them, and moving secure frames is what breaks MoveAny.
- `InterfaceOptions.lua` (`/wl cvar`): hidden game options as CVars (from Advanced Interface Options) and a CVar browser.
  A CVar is set out of combat only, through `pcall`, and only one that exists on the client is shown. The values set there
  are kept in `db.cvars` (put back at login, in the profiles); a change made elsewhere updates them (SetCVar hooks).
- `ItemLevels.lua` (`/wl ilvl`): from SimpleItemLevel. Marks live on a child frame of each Blizzard item button, kept in a
  weak table (nothing written in Blizzard's tables); it does nothing while SimpleItemLevel itself is loaded.
- `GuildPositions.lua` (`/wl map`): guild members on the maps. It sends addon messages to the GUILD (the user asked for it),
  with GuildMap's prefix `GuildMapEx1` and fields so both addons see each other: keep that format. Pins through
  HereBeDragons in `Libs/` (upstream, loaded first in the .toc; it has the Forever client since version 35, the GuildMap
  addon keeps its own "-gm" copy under another name). HereBeDragons-Pins takes a
  new world map pin at each `AddWorldMapIcon*` and frees the old one only when the map refreshes: a moved icon is removed
  first (`RemoveWorldMapIcon`, as `Transports.lua` does), else pins pile up while the map is closed. A line that changes
  neither the place, the class nor the options (`PlaceKey`) places nothing again: each minimap add makes the library
  update every pin.

## DoesItDie (a module made from a ported addon)
`DoesItDie.lua` = the module (key `doesItDie`, Raid > Combat, `/wl did` and `/did`); `DoesItDie/` = DoesItDie 0.8.3 by Joe
Greive (MIT, `LICENSE` kept) made into the module on 29/10: `DoesItDie.lua` (DoT tracking, its events, the driver,
`ns.Command`), `Display.lua` (target marker and kill icon), `Nameplates.lua`, `Focus.lua`, `Execute.lua` (`/wl did exec`
probe), `Frames.lua` (EllesmereUI's target / focus frames, found by name), `Options.lua` (the tab: sub-tabs and live
preview), `Locale.lua` + `Locale_frFR.lua` (spell texts read in English and French only). Shared through `W.Space("DoesItDie")`.
- **Off by default, switched at once**: `ns.Allowed()` = the module's switch, Settings > Modules, the guild check, no
  original DoesItDie addon loaded. `ns.SetActive` registers / unregisters the events (a frame of its own: the spell cast
  events for the player only, `UNIT_COMBAT` for every unit, too frequent for `W.On`) and forgets every DoT. `W.On` of the
  module file (target change, entering world, combat) switch it back on after Settings > Modules.
- **Secret tick amounts** (build 70755: `UNIT_COMBAT` `amount` is `SecretValue`): `onSecretTick` counts a hit of a DoT's
  school as the tick nearest in its window (fresh slot), on timing alone; no size is checked or learned, and another
  player's same-school hit in that window can pass for a tick. Smoke: `openworld.lua` fires secret amounts (`M.Secret`:
  the fake client models predicates, not a field flagged `SecretValue` alone).
- **Only the mobs**: `UNIT_COMBAT` comes for every unit token (the raid's: hundreds a second in a fight); a wrapper in front
  of the timed handler drops every token but `target`, `focus`, `softenemy` and `nameplateN` (`mobUnit`, one table
  lookup). The last outcome (hit / avoid, for the cast's look-back) is kept per mob (`lastOutcomes`): another unit's hit
  never hides a mob's avoid. Each plate's token <-> its mob's key is read once on `NAME_PLATE_UNIT_ADDED` (and when the
  module comes on or the world loads: `readPlates`): `unitKey` answers a plate token without a pcall, the 10 Hz nameplate
  pass draws only the plates of mobs with a DoT (`ns.dottedPlates`), `isObservable` needs no loop. Measured by the
  "DoesItDie on" phase of `smoke.js --open-world` (audit of 29/10 b).
- **One driver**: the target marker, the nameplates and the focus are drawn 10 times a second by one `OnUpdate`, shown only
  while a DoT is tracked, a cast estimate runs, the tab's preview is on or the kill icon test runs (`ns.Wake`; it hides
  itself after the pass that hides everything). At rest, switched on: 0 ms. The look is applied again only when a setting
  changes (`ns.lookGeneration`, bumped by `ns.reattach`).
- **Secret values**: target health, mob GUIDs (instances) can be secret: health only ever goes into StatusBar min / max (the
  widget compares), GUIDs fall back to the nameplate token. Never `COMBAT_LOG_EVENT_UNFILTERED` (Forever forbids it).
- **Saved**: options = scalars of `W.db.doesItDie` (profiles); `ticks` (learned tick sizes) and `log` (300 trace lines) are
  data. A hit that matches no DoT writes its "HIT" line only with `/wl did debug` (in a group, other players' hits filled
  the 300 lines within seconds). `ns.Sanitize` puts back a number out of its slider's range or an id out of its list (imported profile).
  With the original addon loaded, ours stays off.
- Removed from the original: its own window and Blizzard settings page, the custom frame paths and the pick mode, the
  other 5 languages, the window language.

## Myslot (a module made from a ported addon)
`Myslot.lua` = the module (key `myslot`, Options > Small automations, `/wl myslot` and `/myslot`: `load name`, `clear
action | macro | binding`); `Myslot/` = Myslot 6.2.1 by Boshi Lian (Apache-2.0, `LICENSE` kept) made into the module on
29/10: `Codec.lua` (the text format), `keys.lua` (its binding / key / modifier numbers, unchanged), `Myslot.lua` (reading,
`ns.Parse`, `ns.Risky`, `ns.Restore`, `ns.Clear`), `Tab.lua` (sub-tabs Profile, Saved profiles, Parts, Delete),
`MySlot.proto` (the schema, not loaded). Shared through `W.Space("Myslot")`.
- **The format never changes**: other Myslot users and the saved exports read it. "#" lines, then base64 of { 42, 86, 4,
  22, CRC32 big endian, Charactor message }. `Codec.lua` writes the 6 messages by hand as lua-pb did: fields in tag order,
  nil left out, repeated fields one by one, a varint past 2^32 cut to 32 bits, a negative one as 10 bytes, a message with
  a required field missing not written (lua-pb's Serialize gave false) and not read, an unknown slot type read as missing
  (so refused). Comments stripped with Myslot's own patterns. Checked by the bench phase "Myslot format" (below).
- **In the click** (AGENTS.md rule 7): Export (it picks up and puts back a macro slot that shows a spell), the backup and
  the import run in the click of Export / the confirmation's Yes, in one go (no coroutine or timer: the old import was
  driven by `C_Timer`); refused in combat at the click and again at the Yes. The deletions (`ns.Clear`) only from a
  `W.Confirm`.
- **Untrusted text**: a paste of 500 KB at most (`ns.MAX_TEXT`), decoded with bounded reads (`pcall`). `ns.Parse` then
  refuses a text with more entries than a real export (180 slots, 10 pet slots, 150 macros, 1000 bindings, 100 click
  bindings) and leaves out, counted in `msg.leftOut`, slot ids that do not exist or come twice and macros past the game's
  limits; a macro name loses its `[%c|]` (the bars show it). Those limits count **letters**, as the game's macro window
  (`letters="16"` for the name, `letters="255"` for the text: an accent takes 2 bytes), with 4 bytes per letter at most.
  The text's limit is on what the game gets (`Unify`: no `\r`, no blank at either end; a saved text may end with a line
  break), after a bound of 8 bytes per letter on the saved one.
  Before the question, `ns.Risky` lists every macro command off `W.MACRO_CMDS` (Settings.lua) and every chat line, and
  the key bindings that click a button or run a macro (`W.Plain` on names and lines). In `ns.Restore`, a value the game
  refuses with an error is counted and the import goes on (`CreateMacro` and each slot, pet slot and the click bindings
  under `pcall`); what is left out is told in **one** chat line at the end, never a line per entry. Paste only: no addon
  message, nothing received from other players.
- **Saved**: `W.db.myslot`: options `allowClear`, `sort`, `myClass` (scalars, in profiles); data `exports` (100 at most,
  4 MB in all, `ns.MAX_SAVED`, checked by the tab's Save and at login, { name, value, class }) and `backups` (3, { value,
  time }; not in the 4 MB, their growth must not remove a profile at login), checked at login. With the original addon loaded, it
  keeps `/myslot`.
- Removed from the original: its window, minimap button (LibDBIcon / LibDataBroker), Blizzard settings page, chat-link
  sharing (`share.lua`), lua-pb, locales, the retail parts (talent loadouts, Cooldown Manager, the pre-11.0 spellbook),
  "Force import" (a bad checksum is refused), `/myslot trim`, "clear action bars before import" (the import empties the
  chosen bars' other slots anyway).

## Test all and Cost
- **Test all** (`/wl test`, header button): `W.RegisterTest(label, enabledFn, runFn, stopFn)` in the module file. A test must
  end by itself (timer) and `stopFn` must hide it. Never send addon / chat messages from a test.
- **Cost** (`/wl perf`): every `W.On` handler, `W.After` timer, roster and ready function is timed (max of one run, count,
  total). A hook on Blizzard code that can run often (`hooksecurefunc`, `HookScript`, tooltip callbacks) is wrapped with
  `W.Timed("label", fn)` so it shows there too (see `ItemLevels.lua`). Anything that must run every frame (`OnUpdate`) is
  only set while its frame is shown, and throttled (0.1 s or more) when a timer text is enough.

## Skyborne (4th addon, load on demand)
`WarLegendRaidTool/Skyborne.lua` = loader (`W.LoadSkyborne`, on `PLAYER_ENTERING_WORLD` only if `UnitRace` token is "Skyborne", and `/wl sk`).
`WarLegendRaidTool_Skyborne/` = port of "Skyborne Leyline & Convergence Marker" 0.4.1 by tr0tsky (MIT): `Data.lua` (`WLRTSkyData`),
`Main.lua` (map pins, Blizzard settings page, export, `WLRTSkyborne.Command/Start`), `Comm.lua` (hidden channel `SLLCMShare`A/H, prefix `SLLCM`:
kept as the original so its users are heard; on by default; NOT guild messages, so no `lodPrefix`), `Scan.lua` (minimap blips), `Pins.xml`.
Saved in `WarLegendRaidTool_SkyborneDB`. The addon is loaded after login: `ns.Start` / `ns.CommStart` replace ADDON_LOADED / PLAYER_LOGIN.
Removed from the original: About / Discord page, first-run popup, "show on non-Skyborne", dev/test commands, `Watch` hooks.
The folder is in `.gitignore`'s allow list, `tools/sync.sh`, `tools/check.js` and the release workflow.
`Comm.lua` reads nameplates / target / mouseover (the phase) in the open world only: `inInstance`, set by `OnWorld`.
What `Comm.lua` takes from the public channel: `SLLCM` with `channel == "CHANNEL"` only (`/wl sk share debug` prints what came on
another one), 200 entries per map, 40 maps, and `MAX_KEPT` (2,000) sightings and "not there"s together per faction; past it only
ours and those of the zone and phase I am in get in, and what has expired is dropped first, once a minute at most. Debug
lines show a stranger's text through `W.Plain` (the debug setting is saved).

## Checks and watch (tools/, .github/: not shipped)
- `tools/check.js` (offline, the project rules), `tools/.luacheckrc` (Luacheck: unused / lost values, `not x == y`,
  shadowing; the warnings already looked at are listed per file, a new one fails the CI). `check.js` also counts the
  upvalues of each function as Lua 5.1 does (the locals of enclosing functions it uses, those its inner functions use
  too): an error above 60 (WoW refuses the whole file; fengari takes 255, the smoke test never sees it), a warning above
  50 (`Libs` not counted). With Lua 5.1's own compiler (`luac5.1` on PATH or `LUAC=<path>`; the CI installs Ubuntu's
  `lua5.1`, the PC has none), `check.js` also compiles every file the .toc files load, `Libs` included (136 today), as
  WoW loads it (`luac5.1 -p`, a BOM dropped): every limit of 5.1, not only the upvalues. Missing in the CI (`CI` set) =
  a problem; a luac of another Lua is refused.
- `tools/wow-api.js`: model of the game's API from Blizzard_APIDocumentationGenerated in Gethe/wow-ui-source, branch
  `forever` (cloned into `tools/.cache`, 50 MB). `check` lists the C_ functions / Enum / Constants the addon uses that
  the build does not document (also through a local alias, `local C_Item = C_Item`), and the old globals called directly
  (with or without a guard; `deprecated shim` = only a Blizzard file that returns at once unless the CVar
  loadDeprecationFallbacks is on defines it: the Blizzard_Deprecated* ones and Deprecated_PaperDoll). The files of the
  `Libs` folders a .toc loads (directly or through an .xml) are checked too, listed apart under "Libs" (`lib ...` lines):
  upstream code kept unchanged, so a finding there is reported, never fixed in the library. `C_ form not tried first X (C_Y.X)`:
  a global Blizzard's own loaded code no longer calls, with a documented replacement (`C_Y.X`, or the C_ function its
  shim calls: `IsPlayerSpell` -> `C_SpellBook.IsSpellKnown`), called without trying the C_ form first (above it in the
  same function, or as the fallback of an `if` testing `C_Y`): Forever loads no deprecation fallback, so likely nil there.
  Names already looked at are in `tools/api-baseline.txt`; only new ones fail.
- `tools/sync.sh` copies to the `_forever_` client only (the Classic beta is no longer used); `WLRT_GAME=<AddOns folder>` restricts it to one.
- `tools/forever-report.js [--since DATE|all] [--all]` (read-only): what a game session left on disk - installed version vs the repo,
  our Lua errors from !BugGrabber (file:line, count) since the installed files, `auditLog` (refused, peaks, slowest work, CPU), `bgMessages`,
  login errors; exit 1 when one of our addons raised an error or the audit refused a message.
- `tools/smoke.js` + `tools/smoke/wow.lua` (the fake client) + `tools/smoke/scenario.lua`: fengari (Lua 5.3 in JS) runs
  the four addons twice (fresh English install; /reload with the saved data, French, Skyborne character): login, every
  `/wl` command alone and in a raid, every tab, Test all, ready check, pull, combat (protected frames changed in combat
  are listed as the game would block them), hostile addon messages on every prefix (from guild mates, strangers and a raid
  assistant; `--seed S`, default 12345: the same seed and `--fuzz N` send the same messages, the one behind the first Lua
  error of each prefix / event is printed as a Lua string), own messages replayed 100 times, shaped hostile messages (own
  messages with one field replaced, the fields Classes / Layers / Raid Buffs keep and show), every tab drawn again, chat
  lines of other players (whispers, Battle.net, group / guild / public chat, system, battleground, loot; junk and lines
  past 255 bytes; InviteTool, `!sr` and Summon off then on; the chat filters run on each line), pasted texts (profile,
  Myslot, Raid Groups preset, soft-res CSV: junk, huge, nested, NaN / inf, escape codes, separators, one long line, 1 / 16 /
  256 KB, a valid export cut at 20 places), long texts, the hardening of the master audit (phase "hardening": who each
  prefix is taken from, as `Dispatch` tells the audit log; Raid Buffs popup limit; both prompts; a forged stream of empty
  deflate blocks; Skyborne's channel, cap and debug text; answers about my character; the vote window; limiters past 200
  senders; the Yes of a remote prompt), event floods. Verdicts: a chat line < 1 s, no chat line and no
  action but AGENTS.md's accepted exceptions (keyword invite 1 per 30 s per sender, `!sr` answers 3 per 10 s); a paste
  < 1 s, refused or in the confirmation with the saved data untouched (a preset / soft-res list: saved in a checked
  form), stopped by a watchdog past 3e8 Lua instructions (`debug.sethook`: an endless loop fails its case instead of
  hanging the run; the whole export must not be refused); no escape code of another player shown live: the hostile
  pieces carry a mark inside their codes and `M.Shown` (`wow.lua`) reads every text shown (widget text, chat line,
  tooltip line, popup, print) for a live `|T`, `|A`, `|K`, `|H` other than an item link or a line break of the pieces,
  with the line that showed it. Secret values (`wow.lua`, end): in combat or an encounter, the functions / events the
  Forever docs flag `SecretWhenCooldownsRestricted`, `SecretWhenAurasRestricted` or `SecretWhenInCombat`, and always
  those flagged `SecretWhenLossOfControlRestricted` (70707: `C_LossOfControl` data, `M.loc` in the fake client; the
  "loss of control" phase checks that CCAlert still shows from it)
  (`tools/wow-api.js` puts their returns / payload and structures in the model) give secrets (not `NeverSecret` fields,
  booleans, unit tokens): `issecretvalue` true, `type` the value's type, `W.Safe` nil, `tostring` / `tonumber` /
  `string.format` / string and math functions give secrets (wrapped in JS: `SMOKE_WRAP`), comparing (`==` too),
  arithmetic, concatenation (`table.concat` too), `#`, indexing or a table key raise a Lua error at the addon's line
  (`smoke.js` adds `==` and table keys to fengari: one line compiled into its `lvm.js`, `ltable.luaH_get` wrapped), so
  does a secret given to `SendAddonMessage` / `SendChatMessage` (the docs: NotAllowed / AllowedWhenUntainted, the addon
  is tainted); a secret written in the saved variables is a problem; a self-test checks it all each run.
  `M.spellCooldowns[id] = { start, duration }` models `C_Spell.GetSpellCooldown` (RaidCooldowns check: a cooldown cast
  in combat is not answered ready); `C_SpellBook.IsSpellKnown` / `IsSpellInSpellBook`: the player knows the spells
  asked about, but those of `M.unknownSpells`. Limits: frames draw nothing, the server never answers, spells the game flags never
  secret are secret here: it proves the code runs, not that a feature works in game. The fake client follows FrameXML
  where the addon depends on it: pools reuse their objects, the world map is a MapCanvas (no map before its first opening,
  pins from pools), a frame becomes protected when a secure frame is its child or is anchored to it. It follows Lua 5.1 /
  WoW where fengari differs: `unpack` / `strsplit` give 8000 results at most, `bit` returns unsigned 32-bit numbers, a hex
  literal past 32 bits is read as its number (fengari's integers have 32 bits: an integer sum or product past 2^31 wraps,
  write a float literal, `256.0`, where game numbers can grow that big); not modelled: `pairs` walks a table
  constructor's array backwards in fengari.
  Phase "Myslot format" (`tools/smoke/myslot.lua`, loaded from `M.smokeDir`): a model of the action bars, macros and key
  bindings (`GetActionInfo`, `PickupAction` / `PlaceAction` swapping with the cursor, `CreateMacro`, `SetBinding`...);
  Myslot 6.2.1's own exports of two setups (made by its lua-pb code before its removal, 29/10) must be read and written
  back to the same bytes and come out of the module's Export of the same setups; 300 random messages of every field
  round-trip; cut payloads and texts never raise an error; the tab's Import changes nothing before the confirmation's
  Yes, nothing in combat, then puts the profile back (exported again: the same bytes) after saving a backup;
  `/wl myslot clear macro` asks, then deletes in the Yes. Also: each list at its limit read whole, one entry more refused,
  a paste of 460 KB with 38,000 slots refused (English pass only: 8 s in fengari); a macro of 255 letters saved with a line
  break goes whole on its slot; a made-up profile through the tab (slot
  ids 500, 501 and 0, a macro, a spell, a pet spell and click bindings the model refuses with an error, spells and items
  not known): no Lua error, the import goes to its end, one line for all; the 4 strings of the export's header hidden (the bench's `_G` reads any ALL_CAPS global as its
  own name: the phase swaps its `__index`): Export and Import work; Save and the login check stop at 4 MB.
  Phase "Dev verify" (`tools/smoke/verify.lua`, last: the session watch stays on once loaded): the only phase that loads
  `WarLegendRaidTool_Dev/Verify.lua`, with a fake `C_Secrets`. A whisper, an invite, addon messages, a quest window, a fight and a
  chat line, then `/wl verify quick`, `copy` and the full run: one line per probe, no probe error, no other player's name in the
  lines or the report, nothing sent, the report reads back, refused in combat.
- `WarLegendRaidTool_Dev/Verify.lua` (`/wl verify`, never in the zip): for the first night in the game. From login it watches what
  only the session shows, and sends nothing: name forms of whispers and invites, our chat lines and their echo, our restricted calls
  and whether they worked, blocked actions, the channel and sender form of our addon messages, a quest giver's unit, cooldown fields
  after a cast, `C_Secrets` and the reads that come back secret 2 s into the first fight of each kind of place, our invites against the
  game's line `ERR_INVITE_PLAYER_S` (`invitename`, counts and forms only: an invite by full name can reach another character with
  that first name, forever-bugs issue 24). Probes `eventnames` (`W.EventNames`, `C_EventUtils.IsEventValid`: `W.On` registers through
  `pcall`, a refused name never fires, silently) and `errorcap` (100 Lua errors in a session, all addons: reported on build 69893,
  the client stops delivering them until `/reload`). `/wl verify` also
  runs its probes and the module tests, then opens one report (context, every line, our errors with their stack, the busiest work)
  to copy: paste it to Claude, `node tools/verify-live.js --decode` reads it. `quick` skips the tests, `copy` opens the last one.
- `node tools/smoke.js --open-world` (`tools/smoke/openworld.lua`, one English run, about 20 s, also in the CI): a guild of
  120 and a raid of 40 outside instances (`M.SetupWorld`: two continents, a few zones, positions for HereBeDragons).
  [1] enemy player frames of the danger alert (40 at most, clicks right after combat, nothing secure changed in combat),
  frames drawn in a raid; [2] the raid forming, the same events with 10 and 40 players, the PvP addon loaded, the
  addon's own lines sent by 39 raiders / 119 guild mates, OnUpdate at rest, `W.BusiestWork`; [3] 119 members sending
  GuildMap lines built from the addon's own line (map never opened, open on a zone / the continent, closed; I move; edge;
  "gone" line; silence; return): members placed, pins drawn, world map pins left active, frames reused. Fails on a Lua
  error, a blocked action, a chat line or a failed check. fengari ms only compare with each other.
- `node tools/smoke.js --bg` (`tools/smoke/battleground.lua`, one English run with a Skyborne character, about 20 s, also in
  the CI): Alterac Valley 40 vs 40. The fake client models the battleground (`M.instance = "pvp"`, `M.scores` = the
  scoreboard read by `C_PvP.GetScoreInfo`, `M.bgFaction`; `RequestBattlefieldScoreData` answers with
  `UPDATE_BATTLEFIELD_SCORE`). `M.frameStats` gives the cost of each simulated frame (one step of 1/20 s: only the time in
  the addons' code; an event the scenario fires between two steps counts in the next one), reported as average,
  percentiles, worst frame and what it did (`M.costs` on: handlers, OnUpdate, timers by the file:line of their callback; a
  `Spread` driver by the file:line that asked for it). The auras are read as a mage's frames read them (`M.auras`: 12 buffs and
  2 curses on each ally, readable, the worst case; `C_UnitAuras` gives a new table per read, nothing without `M.auras`).
  `RegisterUnitEvent` keeps to its units, as the game. Phases: the raid forming (39 joins, 3 roster events each), rest at the start, a fight (20 enemies on nameplates, about 280
  UNIT_HEALTH, 160 UNIT_POWER_FREQUENT, 160 UNIT_AURA a second, targets, mouseover), combat in / out with players coming and
  going, dead at the graveyard, roster / scoreboard floods, back outside (PvP frames hidden, roster cost), the test mode
  before any battleground and after one (my own button shown), the next battleground and a fight in it. Fails on a Lua
  error, a blocked action, a chat line or a failed check. To compare with the code before a change, run the same bench on
  the addons of `HEAD` (`git archive HEAD <the four folders>` into a scratch folder with a copy of `tools/smoke*`, then
  `NODE_PATH=tools/node_modules WLRT_WUS=<the UI source> node tools/smoke.js --bg` there).
- `--quiet` (any of the three modes): only what fails (each Lua error and the message behind the first one, blocked
  actions, the FAIL lines of every verdict, failed checks, the chat lines / actions sent when one is counted), under one
  line per pass: problems, seconds, counts (`== fresh install, English client: no problem in 50 s (0 Lua error(s), ...)`);
  what the addons print is not written out. Same problems counted, same exit code; without it the output is the full one
  (the CI and the user read it). When all passes: 2 or 3 lines / 200-450 bytes instead of about 110 lines / 8-10 KB per
  mode. Agents run it first; on a failure, `--quiet --verbose` (every FAIL line, the stack of each Lua error) or
  `--verbose` alone (everything).
- `tools/deps-watch.js` + `tools/watch.json`: upstream version of each embedded library, latest release of the ported
  addons, edits of Blizzard's add-on policy, Luacheck release, and the community tracker of the game's bugs
  (`ClassicWoWCommunity/forever-bugs`: state of the issues we depend on; newest issue whose title speaks of addons, the API, taint
  or secret values, listed without `@` or `#` so that our issue neither notifies nor links back). `reviewed` = the upstream value
  already looked at.
- Workflows: `wlrt-ci.yml` (every push / PR: check.js with Lua 5.1's compiler, Luacheck, wow-api check, smoke, open world and battleground smoke), `wlrt-build-watch.yml` (hourly:
  new build or UI source commit = one issue, with the API check and smoke results for a UI commit), `wlrt-deps-watch.yml`
  (Mondays: one issue per new upstream value), `.github/dependabot.yml` (pull requests for the pinned actions and tools).
  Scheduled workflows run from `main` only.

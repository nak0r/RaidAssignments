# Changelog

All notable changes to RaidAssignments (WotLK 3.3.5a).

## v0.9.18
Adds the Loot Tracker (with raid sync) and the DKP system. Built on `0.9.17-synctest`.

### New
- **Loot Tracker:** records the loot that drops from boss kills in raid instances, and who received each item. A drop is picked up from the loot window opened on a boss corpse (or a chest right after a kill), from group loot roll frames, and from "receives loot" chat lines, and counted once per kill. It works whether or not the Loot Changer is on, is local to your computer, is not synced, and records nothing in test mode. Keeps the newest 300 drops.
- **Loot Tracker sync:** addon users in the same raid share their loot records (own channel, no change to the assignment sync). Kills are matched by boss, instance and an age-based timestamp, so differing computer clocks do not create duplicate kills; merging keeps the larger count and the larger number of copies each player received, so a repeated or late message changes nothing and bosses that drop several copies of one item stay correct. Only changed records are sent, after a random wait, and a client stays quiet when someone else already covered it. Joining, reloading or zooming in asks the raid for missed drops (`/ras loot sync` does it on demand). The **Share with raid** checkbox in the window (or `/ras loot share on|off`) switches sharing on or off; it is on by default and tracking itself keeps working when it is off; records you cleared are not taken back. Chat pairs such as "X won" + "X receives loot" are counted once per copy.
- **Loot Tracker class colors and diagnostics:** winners are shown in their class color (the class is shared with the other addon users too). `/ras loot status` shows whether tracking and sharing are on, the last boss kill this client saw, the sync message counts and which players it has heard from; sync traffic and loot lines ignored because no boss kill was seen are written to `/ras log`.
- **Loot Tracker kill matching:** two sightings of one boss count as the same kill only within 30 seconds (was 10 minutes), so the same boss killed again a few minutes later is a separate kill and its drops are not merged into, or blocked by, the earlier one. `/ras loot sync` now also restores kills you cleared; automatic syncs still do not bring them back.
- **Loot Tracker wrong-boss drops:** looting a raid boss's corpse files the loot under that boss even if the kill was not detected, instead of under the previous one. A "receives loot" line no longer adds an item by itself (it picked up trash loot); it only names the recipient of an item seen on a corpse, chest or roll frame.
- **Loot Tracker window:** opened with the **Open Loot Tracker** button in Pug Tools (or `/ras loot`). A **History** dropdown lists the last 10 raids (kills in the same instance less than 6 hours apart); the left list shows that raid's kills with timestamps, and clicking one shows its loot and who received each item. Drops nobody wanted show "everyone passed". Emblems and BoE items from trash are not tracked. **Track drops** switches recording and **Clear selected** removes the chosen kill (after confirmation).
- **`/ras loot [N|on|off|clear]`:** with no argument opens the window. A number prints the last N drops to chat (default 15). `on`/`off` toggles tracking and `clear` empties the list.
- **DKP system (replaces QDKP, compatible with it):** `DKP.lua` (data, notes, operations), `DKPSync.lua`, `DKPBid.lua`, `DKPBidRules.lua`, `DKPUI.lua`, `DKPManager.lua`, `DKPBidUI.lua`, `DKPBidRulesUI.lua`, `DKPWindow.lua`, `DKPQuery.lua`, `DKPExport.lua`, `DKPBackup.lua`. Guild members' DKP live in the guild note in QDKP's own format (`Net:120 Tot:300`; officer note by default, public note optional), so QDKP users and this addon read the same numbers; an alt's note holds its main's name in the first word, as in QDKP. Players outside the guild are **externals**, and **standby** members receive raid awards too. Charge, award, **raid award** (everyone online plus standby, alts count once with their main), **zerosum**, **decay** (raid or guild), direct value edits, and a **log with undo** (single entries or a whole group). **Officer sync** shares the log and externals in the raid (guild rank checked; entries are idempotent, undo only turns on, externals use version numbers). Writing notes needs the guild right to edit them; the guild roster is set to show offline members. Winner DKP also appears in the Loot Tracker.
- **DKP windows:** the **DKP Manager** (`/ras dkp`, or **Open DKP** in Pug Tools: raid award, decay, post, refresh notes, export, snapshots, options) and the **DKP Roster** with three tabs: **Roster** (raid / guild / externals / standby, sortable Net / Total / Spent, the guild list with alts folded under their main and ranks in guild order, a side panel with charge / award / zerosum / standby / change data / recent log), **Log** (grouped entries, undo, export) and **Bidding**.
- **DKP roll offer bidding:** run step by step by the leader or an assistant: start, call outbids, call rolls, set winner. Raiders say `50`, `bid all`, `25 roll` / `roll 25` (a roll offer at that price) or `roll` (joins the offer). A plain bid above a roll offer cancels the roll; once rolls are called anyone in the raid with enough net DKP may `/roll` without confirming in chat, the first genuine 1-100 roll counts, the highest roll wins and pays the roll price, equal top rolls re-roll among themselves; the winner is charged in one click.
- **DKP keyword rules bidding** (`/ras dkp bid mode rules`): QDKP-style rules, one per line: `keywords | value= | dkp= | min= | max= | eligible=`, with formulas over `$n`, `$net`, `$total`, `$spent`, `$roll`, `$minbid`, `$maxbid`, `$higherbid1`, `$higherbid2`, `$mintowin` and `$bids`. Bids come from raid chat and/or whispers. Presets (Plain bids, Second price, Ni Karma, Need / greed), a rules editor with a test box (`/ras dkp bid rules`), tie rolls among equal top values, a last call and a countdown before the winner is set.
- **DKP whisper queries** (off by default, `/ras dkp whisper on|off`): `?dkp` / `!dkp`, `?dkp <name>` and `?log [name]` / `?report [name]` are answered by whisper, optionally hidden from your chat. With QDKP's own on-demand whispers on, only the `!` forms are answered here.
- **DKP export** (`/ras dkp export`, **Export...** in the Manager or **Export** in the Log tab): standings (raid / guild / everyone) or the filtered log as plain text, CSV or an HTML table (item links go to Wowhead).
- **DKP snapshots:** up to 5 snapshots of every player's total and spent, taken automatically before a guild decay or a restore (`/ras dkp backup [label]`, `backups`, `restore <n>`, or **Snapshots...**). A restore writes the differences as one logged group, so **Undo whole group** reverts it.
- **DKP with QDKP loaded:** when QDKP_V2 is loaded and the source is `auto`, RaidAssignments defers to it for reading and writing. Raid awards and zerosums need a running QDKP session (and the zerosum giver), single awards and decays are uploaded to the notes, guild decays are refused during a session, success is checked by comparing net DKP, guild members QDKP does not list are refused, and the standby / session status is shown.

### Removed
- **DKP hours:** hours are no longer read or tracked (a `Hrs:` value already in a note is kept as is), externals have no hours field and the 7-day columns are gone. Automatic boss kill awards, raid award shares and bid price options were removed before release.

### Added
- **Loot Tracker Clear raid:** a button that removes every kill of the selected raid, after a confirmation.

### Fixed
- **Loot Tracker Gunship and Valithria:** both are now recorded as their own kills (Gunship by the victory yell, Valithria by Dreamwalker's Rage), so their chest loot no longer lands under Lady Deathwhisper or Festergut. Needs the English client.
- **Loot Tracker non-boss loot:** gems and recipes are only recorded when seen on a boss corpse, and a chat line or a roll without a boss corpse can only add a new item within 5 minutes of the kill. Recipients of items already recorded are still filled in for 20 minutes.

### Changed
- **Loot Changer boss detection:** the boss scan also runs in any raid while the Loot Tracker is on. Loot swaps still only happen inside the Loot Changer's own raid filter.

## v0.9.17-synctest
Test build for the sync fixes (local only until raid logs confirm them). Built on `0.9.16-widgettest-default`.

### Changed
- **Popout close button hidden:** on first placement the popout sits so the logo covers its close X. Drag it to reach the X.
- **Widget starts in the middle of the screen:** on first start, and after Reset, the logo is centred (it was 150 px below centre). Drag it anywhere; the spot is saved.
- **Popout size:** 272 px wide and 353 px tall on every tab, so it no longer resizes when you switch tabs.
- **Popout opens beside the logo:** the first placement puts it up and to the left of the logo centre. Dragging it still saves the spot.
- **Post tab order:** Paladin Buffs first, then the general spells, Post General Assignments, then ICC and RS sections. Hover a button for the chat lines it will post.
- **Raid tab layout:** the target of an assignment sits directly under its assignee. Lines and the Assistants and Loot rules lines that are too long break after their label, with the rest indented. Encounter names are gold.
- **Syncs are handled during combat:** the combat lockdown on addon messages is gone. Every sync message is read as it arrives, in combat too, so a sync that arrives right after a pull is no longer split or lost. Only the final step is held: a finished sync received in combat is applied 2 seconds after combat ends (once, in order). Sends also keep going in combat, so the tail of a sync sent just before a pull is no longer held back. Screen refreshes still wait until after combat.
- **Sync watchdog:** with messages no longer held, the 15 second "never finished" timer no longer runs into combat.
- **Debug on by default:** Debug is switched on once on upgrade (saved flag `debugForcedOn`); after that your own setting is kept.
- **Minimap button clicks match the widget:** left-click opens the assignments popup in a raid/test mode (main window outside a raid), middle-click opens/closes the main window, right-click opens Widget settings (was Options). The tooltip lists all three. The popup is shared with the widget: the first time it pops out of whichever button opened it, then opens at its remembered spot.
- **Debug log size:** the log holds 2000 lines (was 300). When full, DEBUG lines are dropped first, oldest first, so WARN, NOTE and ERROR lines last through a long night. The log window redraws at most 4 times a second.
- **Log cleared once on upgrade:** the debug log is emptied the first time 0.9.17-synctest loads, so tester logs start clean. It is not cleared again after that.

### Fixed
- **Popout tooltips** draw above the popout instead of behind it.
- **Popout heading** reads "Raid assignments — ICC" (was the full instance name).
- **Edits made in combat overwritten:** an edit held until combat ends was no longer treated as unsent, so a sync that arrived in the same fight (for example from an assistant on an older version) replaced it and the edit was lost. A held edit now keeps the "unsent local edit takes precedence" rule until it is sent.
- **Widget popup missing general assignments:** Aura Mastery (with its type), Divine Sacrifice, Innervate and Focus Magic never appeared in the popup. They now show on the Assignments tab (yours only) and in a new General assignments section on the Raid tab, in any raid.
- **Widget popup listing you as a tank:** the Assignments tab no longer shows your Main Tank / Off Tank role; tanks are shown on the Raid tab only.
- **Leader's edits ignored after a relog:** a relog or reload restarted the leader's revision at 0 while the raid kept the higher one, so the leader's next edits were ignored as older by everyone else. Edits are now numbered above the highest revision other addon users have announced.
- **Old clients overwriting newer assignments:** a sync with no revision (from a v0.9.13 or older client) is ignored once you have a revisioned state, with the log line "legacy sync without revision ignored (already at rev N)".
- **Repeat lines after /reload:** repeated log lines now merge with the saved top line and show a time range, e.g. `23:00:01-23:00:09 [DEBUG] BuildRows tab=GEN (x5)`.
- **Log format errors:** a log message whose format fails now keeps its arguments instead of losing them.

### New
- **Popout buttons:** Post (the Post tab), Pug Tools (opens the main window on the Pug Tools tab), MS Changes (the main spec list, for everyone) and OF (runs `/of`, shown when the OnlyFlasks addon is loaded). Post, Pug Tools and OF are for raid leaders and assistants.
- **Right-click on a Post button:** opens that assignment's section in the main window and scrolls to it. The popout stays open.
- **Session lines in the log:** each login or reload writes `=== session <date time> v<version> char=<name> channel=<channel> debug=<on/off> ===` (kept even with Debug off), the first zone-in logs raid size and leader, and a `date:` line marks a new day.
- **Sync tracing:** every sync start and end is logged with sender, seq, revision, line count, whether it was in combat and a `t=` uptime stamp (orders lines within one client only). A start that replaces an unfinished sync is noted, an end with no matching start is a WARN, and the "pushed full sync" line names the sender.

## v0.9.16-widgettest-default
Built on `0.9.16`: an on-screen logo widget and minimap button with a shared Widget settings window. Settings are local (not synced) and saved.

### New
- **On-screen widget:** draggable logo, shown by default with position/scale saved. Left-click opens the assignments popup in a raid/test mode (main window outside a raid), middle-click opens/closes the main window, right-click opens Widget settings, drag moves it (unless locked). The popup is tabbed: Assignments shows only your assignments (your blessings and current-raid lines), Raid shows leader/assistants (when there are any)/loot mode and rules on top and the current raid's assignments below when ICC/RS is detected — popping out of the widget the first time, then remembering its last location and tab (draggable by the title strip), with a border in the configured window border colour (Widget settings: Logo/Class/Custom for every addon window) and a small **MS Changes** button for the current main spec list. Addon windows now stack cleanly over each other (newest/clicked on top), and the widget stays on top of them all.
- **Minimap button:** same logo on the minimap edge (round or square maps), shown by default independently of the widget; drag around the edge to move it (angle saved). Left-click opens/closes the main window, right-click opens Options.
- **Widget settings** (**Options > Widget** or `/ras widget`): tabbed Widget/Colours (remembered, window resizes per tab). Widget tab: Enable widget, Lock position, Only show in raids (default on; test mode does not count), Hide in combat, Show minimap button; logo set with dark/light Style previews; Scale 50%–200%. Colours tab: Logo, Glow and Window border colours and Hover effect. Reset (on, unlocked, 100%, centred; keeps style/logo/colours) on both tabs. Window position saved, Escape closes.
- **Logo choice:** Default crown (frost-blue ring, no dark/light variant, so Style is greyed out) or Guild SoulShatter (dark/light). Shared by widget and minimap button; existing users start on Default. If guild files are missing (`img\guild\`), Guild is disabled and falls back to Default until they are restored and the UI is reloaded (saved choice kept).
- **Hover & colours:** Glow, Brighten, Grow + glow or None. Logo colour and Glow colour are each Default (original image / set accent: crown frost blue, guild SoulShatter red), Class, or Custom (colour picker). Both buttons share logo set/hover/colours but keep their own dark/light style.
- **Animations & intro:** crown takeover, or guild Streak / Neon write-on / Ember ignite. One plays when the widget first appears after login/reload (loading screens can't swallow it) and when a logo set is picked (guild: random each time); the Widget settings Test showcases them.
- **Widget Test:** showcases class colours, hover effects, then the selected set's animations. Shows the widget even if disabled/outside a raid, saves nothing, and ends on Stop or entering combat.
- **Slash commands:** `/ras widget [on|off|default|guild]` and `/ras minimap [dark|light|default|guild]` (no argument opens the Widget window / toggles the button); both work outside a raid.

### Changed
- **Crown animation rebuilt:** from the new eyes-fade GIF — full image holds, everything except the eyes fades to black, the eyes glow, then fade out and the static logo crossfades back. Previous atlases kept in `img\crown-new\superseded-part1\`.
- **Version:** TOC is now `0.9.16-widgettest-default` and loads `Hover.lua`, `Notify.lua`, `MinimapButton.lua`, `Widget.lua` and `WidgetTest.lua`.

## v0.9.16
### Changed
- **MS spec detection:** new default aliases: `bdk` (Blood Tank), `fdk` (Frost DK), `arp` (Arp Ret), `retri` (Retribution), `disco` (Discipline), and `tank` for Blood Tank, Feral Tank, Protection Paladin and Protection Warrior (each class gets its own tank spec). `sin` no longer matches Assassination. Existing spec lists get these changes once, automatically; your own aliases are kept and specs you deleted are not brought back. No need to click **Reset Defaults**.
- **Loot Changer - swap to Group Loot:** the default delay is now 25 seconds (was 10). A saved delay of 10 is raised to 25 once; any other value you set is kept.
- **No addon work during combat:** syncs (sending and receiving), group/zone refreshes, Loot Changer status updates and automatic PallyPower pushes now wait until 2 seconds after combat ends (a quick re-pull keeps them waiting). Changes made during a fight reach other users right after it, as one sync. The exception is the MS changes list: entries detected or edited during a fight, and MS request, cancel, accept, finalize and edit notices, still reach other addon users right away. Other addons' messages (boss mods) are ignored before any work. The Loot Changer only watches for bosses when the raid leader has a loot swap on, or auto loot is on, and its timers no longer run when idle. A 120/60 second MS finalize warning that falls inside a fight is skipped.
- **Less sync traffic:** only a player who just joined (or reloaded into) the raid announces themselves, and the other addon users whisper their reply to that player instead of sending it to the whole raid. With 10 addon users a join went from about 110 messages to about 10. Works with older versions.
- **Fewer duplicate syncs:** a sync answer held back by combat is dropped if another addon user (for example one on an older version) already sent the same data during the fight. A whispered reply that waited through a fight is dropped if its recipient has since logged off or left the raid, so no "No player named ... is currently playing" message.

### New
- **Loot Changer - wait for a dead master looter:** if the master looter is dead when the swap to Group Loot is due (for example a wipe right after a kill), the swap waits until they are alive again, then waits the full delay so they can run back and loot the boss. A dead raid leader only holds the swap if they are the master looter. The swap stops waiting after 3 minutes, and a new boss pull still cancels it.

### Fixed
- **PallyPower auto-sync skipped in combat:** an automatic push that came up during combat was dropped without a message, so PallyPower stayed out of date until the next change. It now runs once combat ends.

## v0.9.15
### Fixed
- **Syncs failing in a full raid:** a full sync sent a line for every assignment slot, including the empty ones (about 50 lines, most of them empty). In a busy raid some lines were lost on the way, and a sync with one missing line is thrown away, so read-only members often never got the leader's assignments. Empty slots are no longer sent (a typical sync is now under 10 lines; receivers already treat a missing slot as empty), and sync lines go out at about 20 a second instead of 40.
- **Resync stopped for good:** after 3 unusable syncs from someone, the addon stopped asking them for a fresh one until the next successful sync or group change. It now asks again after 60 seconds.
- **Warnings after leaving a group:** a sync that was only half received when you left the group no longer reports "never finished" (or asks for a resync) afterwards.
- **PallyPower not updating on a second push:** each push sent 11 messages per paladin, all at once, and in a full raid some were lost, so a paladin could keep the old blessing (for example Might after the leader changed it to Kings). A push now sends one mass assignment per paladin plus only the class slots that differ (1 to 4 messages instead of 11), and they go out a few at a time. Aura assignments use the same queue.
- **Read-only screens filling in late:** after a loading screen, read-only members now ask for the current assignments again, since syncs sent during the loading screen are lost. Most of the delay came from the failed syncs fixed above.

### Changed
- **Debug log:** newest entry first, in the log window and in the saved file (an existing log is flipped once). The same message repeated back to back is kept as one line with a count, e.g. `BuildRows tab=GEN ... (x4)`.
- **Read-only info screen:** opens on **Your Assignments** (also in the leader's **Preview**).
- **Thanks:** Gopher and Zan added to the quick thanks in the **Made for <SoulShatter>** tooltip.

## v0.9.14
### Fixed
- **Heroic shown as Normal in ICC / RS:** Inside ICC and Ruby Sanctum the heroic toggle is a dynamic difficulty that the base instance difficulty does not include, so the title tag, its tooltip and the info screen's **Raid** line showed Normal while the minimap flag showed Heroic. The addon now reads the dynamic difficulty the same way the minimap flag does. Toggling the difficulty inside the instance also refreshes the info screen.

### Changed
- **Info screen - RS Mana Combos:** each combo is now `Inside Mana Combo:` followed by an indented `Hymn of Hope: Name` line and an indented `Mana Tide: Name` line (same for **Outside Mana Combo**; **Your Assignments** shows only your own line). Empty slots are hidden.
- **Info screen - Detected instance note:** the `Detected (raid leader): ...` text next to the selector buttons uses the small font and the full width to the right edge. If it still wraps, the assignments below move down instead of touching it.
- **Mana Combo announcements:** chat now says `Mana Tide` instead of `Mana Tide Totem`.
- **RS Dispellers:** renamed to `1st Dispel / Hand of Freedom` and `2nd Dispel / Hand of Freedom` (RS tab, info screen and announcements).

### New
- **PallyPower push cooldown (10 seconds):** after a push, **Sync to PallyPower** is disabled for 10 seconds and its tooltip shows the remaining cooldown. Pushes from **PP Auto-Sync** during the cooldown are not dropped: one push with the latest assignments runs when the cooldown ends.

## v0.9.13-mstester
- **New: Spec Match Tester** (**Spec Tester** button in Options; everyone, in or out of a raid). Pick a sender class (defaults to yours), type a chat message, and it shows `Matched: <spec>` or `Not matched` (with what an `ms <text>` message would be kept as). It only checks its own input box, never chat, and records, posts and syncs nothing. A **Spec List** button opens the spec candidate list; edits there update the result right away.
- The TOC version is now `0.9.13-mstester` (built on `0.9.13`).

## v0.9.13
Combines the `0.9.12-addpugtools` and `0.9.12-addpp` test builds.

### New
- **Loot Changer** (Pug Tools, raid leader, local settings):
  - Swaps to Master Looter after boss pull and back to Group Loot after the fight, each with a delay and an optional loot threshold.
  - Auto loots boss items for the master looter, with a quality filter, an item blacklist and Shift to skip.
  - Optional raid filter: ICC, RS, Ulduar, Naxxramas.
- **PallyPower integration:** **Sync to PallyPower**, **Refresh** and the **PP Auto-Sync** option push Paladin Buffs and Aura Mastery auras.
- **`[LEADER]` / `[ASSIST]` modes:** only the leader changes the loot method or edits a finalized MS list.
- **Read-only info screen:** shows raid info, loot rules, the MS list, and assignments by tab or **Your Assignments**. Leaders and assistants see it via **Preview**.
- **Finalize (sec)** setting for the MS list countdown (30 - 600, default 180).
- **Instance tags:** the title tag shows the instance (`[ICC25H]`), and its tooltip shows the raid, loot setup and auto loot states.

### Changed
- **MS list finalize countdown:** starts on **Accept Changes**, stops when the list is edited, and is synced to peers.
- **Edits to a finalized MS list:** go to local chat as `Finalized MS List edited by Name: <changes>`.
- **Read-only notices:** read-only members get only the finalized and edit notices.
- **Locked ICC / RS tabs:** follow the raid leader's instance for everyone.
- **Incomplete assignments:** assignments missing a target or aura type are not shown or posted.
- **Layout:**
  - Section buttons sit on their own line under each heading.
  - Innervate targets only mana users.
  - Send cooldown is 1 second and the burst limit is gone.
- **Documented:** spec matching against the editable spec candidate list (**Spec List**).

### Fixed
- An unaccepted MS list was finalized and locked assistants out.
- Dropdowns closed on their own while the MS window refreshed.
- Post buttons showed over the info screen.
- Several labels overlapped their controls.
- The blacklist fallback icon was broken.

### Sync
- `MS_BEGIN` / `ML_BEGIN` carry three extra fields: finalized, countdown length and edited by. New `INST` / `INST_REQ` messages carry the leader's instance. Update everyone together.

## v0.9.11
- **Peers count:** The header `Peers: N` now counts only other players running the addon, so it shows `Peers: 0` when nobody else is detected (it used to count you). The tooltip still lists you as `(you)`.
- **Raid size and difficulty in the title bar:** The title now shows `[10N]`, `[25N]`, `[10H]` or `[25H]` between the version and the mode tag. It uses the raid instance's setting while you are inside one, otherwise the group's raid difficulty setting, and updates when either changes. Hidden outside a raid.
- **Clear all tabs moved:** The button is back on the main window, in the header to the left of **Refresh** (it moved to Options in v0.9.10). It still asks for confirmation and is disabled in read-only mode. The Options window no longer has it.

## v0.9.10
Slimmer layout for low screen resolutions; no feature changes.
- **Window:** 660 x 450 (was 690 x 520) and wide enough for every Target / Aura dropdown. Rows are 23 px apart.
- **Header:** one line with title, mode, `Roster: N` and `Peers: N`, plus a small **Refresh** button. **Select all** moved to the tab row and is back on ICC.
- **Bottom bar:** one row of shorter buttons. **Clear all tabs** moved to **Options**.
- **Section headings:** flush left with **Select All** (renamed from Select encounter / section / tanks) and the **Post** button.
- **Not in a raid:** only the "Join a raid" banner and **Options** are shown.

## v0.9.9
- **ICC: Select checkbox moved:** The **Select encounter** (and **Select tanks**) checkbox now sits on the left, directly under that section's **Post** button, instead of at the right end of the heading.
- **General: Post buttons moved left:** The per-spell **Post** buttons (**Innervate**, **Focus Magic**, **Aura Mastery**, **Divine Sacrifice**) are no longer on the first row, where the dropdowns covered them. Each now has its own line at the left, above the spell's first row.
- **RS: per-section reports:** Like the ICC tab, every RS section has its own **Post** button (left of its heading) with a **Select section** checkbox under it: **Tanks** (**Post Tanks** / **Select tanks**), **Dispellers**, **Paladin Buffs** and **Mana Combos**. Posts check only the ticked options and start with a `[RaidAssignments] RS: <section>` line (`RS Tanks` for the tanks). The master **Select all** and the bottom **Announce assignments** button still work on RS.
- **Shorter send cooldown:** The cooldown shared by all send/post buttons is now 3 seconds (was 5). The 4-sends-per-30-seconds limit is unchanged. The **Ping Peers** cooldown stays at 5 seconds.

## v0.9.8
- **ICC: per-encounter reports:** The ICC tab no longer has one combined report. **Lady Deathwhisper**, **Valithria Dreamwalker** and **Lich King** each have a heading with their own **Post** button (left) and a **Select encounter** checkbox (right) that checks or clears every option of that encounter. The tank lines have their own **Post Tanks** button and **Select tanks** checkbox. The master **Select all** is gone from the ICC tab and the bottom **Announce assignments** button is disabled there (its tooltip says why). Each post starts with a `[RaidAssignments] <encounter>` line.
- **ICC: Tricks of the Trade:** Renamed to **Tricks of the Trade at Start** (announced as `Tricks of the Trade at Start: Name -> Target`). Its **Target** dropdown now lists the full raid roster. Saved picks are kept.
- **General: Post buttons:** **Post General Assignments** (left of the **General raid assignments** heading) posts every spell below it. Each spell (**Innervate**, **Focus Magic**, **Aura Mastery**, **Divine Sacrifice**) also has its own **Post** button on its first row, posting all slots of that spell in one go. Only checked options are included and the button tooltips preview the lines. These posts share the 5-second cooldown and the 4-sends-per-30-seconds limit.
- **General: Paladin Buffs first:** The **Paladin Buffs** section now sits above the general assignments, with **Post Buff Assignments** to the left of its heading.

## v0.9.7
- **Loot rules and timer no longer lost:** Rebuilding the window (switching tabs, an incoming sync, another addon loading) no longer overwrites text you are typing. Leaving the **Edit Loot Rules** box (clicking elsewhere, switching tabs, closing the window) now accepts it like Enter; Escape cancels the draft. The **Timer (sec)** box is protected the same way.
- **Saved picks are kept:** The stale-name removal from v0.9.5 is gone. Logging in, reloading, zoning, and joining or leaving a group no longer delete saved picks (leaving a group used to wipe everything). Names of players who are not in the group are hidden everywhere (dropdowns show unassigned, tank lines are blank and not announced) and come back if the player is in the group again. Outside a raid nothing shows as assigned (use Test mode to preview).
- **Raid groups only:** The addon now works only in raids (or test mode). Outside a raid, solo or in a party, the title shows `[NO RAID]`, a **Join a raid to use RaidAssignments** banner appears, and all options are disabled except Test mode, Debug logging, Log and Peers. `/ras channel`, `ms`, `sync` and `restore` only print a notice. Party handling is removed from sync, rosters and announcements.
- **New raid starts fresh:** Joining a raid (including converting a party to a raid) clears assignments, tanks and loot rules on every client, like **Clear all tabs**; settings are kept. A joining client then asks the raid for its current settings, and leaders/assistants who have them answer. Logging back into the same raid, or a brief re-detection, keeps everything. `/ras restore` (leader/assistant, inside a raid) undoes the last clear.
- **Other addons ignored:** Other addons loading no longer trigger a group refresh or window rebuild.
- **Window positions saved:** All windows remember where you dragged them. `/ras resetpos` clears the saved positions.
- **Safer sync:** Syncs now carry a revision and a line count. A sync is applied only if it is complete and newer; incomplete or never-finished syncs are discarded and re-requested. It is also ignored while you have an unsent local edit, and an empty sync cannot replace existing data unless it is a deliberate Clear. Only peers with newer data answer a joining or reloading user (the leader first), which ends the push storms and two-way overwrites. Older versions still work but do not get these protections, so update together.
- **Refresh roster / `/ras sync`:** **Refresh roster** now asks peers with newer data to send it (and sends yours if it is newer). `/ras sync` as leader/assistant still force-pushes your data.
- **Log:** Rejected and applied syncs are always recorded in the log, even with debug logging off.

## v0.9.6
- **ICC: Lady Deathwhisper:** New section on the ICC tab with **Divine Intervention** (Paladins, up to 4 slots) and **Tricks of the Trade** (Rogues, uncapped). Divine Intervention targets are limited to Rogues and Druids (the roster has no spec information, so feral cats cannot be told apart from other Druids). Tricks of the Trade targets are limited to Mages. Both are saved, synced, filled in test mode and announced as `Divine Intervention 1: Name -> Target`.
- **ICC: Valithria Dreamwalker:** New section on the ICC tab with **Focus Magic** (Mages, uncapped) whose target list only shows healer classes (Priest, Paladin, Druid, Shaman). It is separate from the Focus Magic rows on General.
- **Target class filters:** Assignments can now limit their **Target** dropdown to certain classes. Test mode picks targets from the allowed classes only.
- **Preview colors:** The "Preview:" lines in the **Announce assignments** and **Post MS Changes** tooltips use the color of the chat they will be sent to (raid chat orange; raid warning and party use their own chat colors).
- **Loot rules need Accept:** The text in **Edit Loot Rules** is a draft while you type; nothing is synced per keystroke anymore. As soon as the box differs from the accepted text, an **Accept** button appears below it (Enter does the same). Clicking it confirms the text and syncs it to the group. **Post Loot Rules** and **Announce assignments** (Pug Tools) accept a pending draft first, since they report the text in the box.
- **Loot rules sync:** The **Edit Loot Rules** text is now part of the normal assignment sync. When a leader/assistant edits it, posts it or clears it (Clear this tab / Clear all tabs), every addon user in the group gets the same text (read-only users see it in the box).
- **Finalize List message:** Using the **Finalize List** button now tells every addon user in the group who did it (`<Name> finalized the MS change list.`); the person who clicked sees `You finalized the MS change list.` The "will be finalized in N seconds" notice is not shown for this path.
- **Leader edits after finalization:** If the raid leader edits the list after it was finalized and clicks **Accept Changes**, all addon users get `<Name> (Raid Leader) edited the finalized MS change list:` followed by the changes (`Added: Name - Spec`, `Changed: Name - Old -> New`, `Removed: Name (was Spec)`; at most 10 lines, then a count of the rest). The leader sees the same lines locally. Nothing is sent when the accepted list ends up unchanged.
- **Accept Changes during the timer:** While the MS countdown is still running, **Accept Changes** is available once something has been recorded. Clicking it asks whether to cancel the timer early; **Yes** cancels the timer (as **Cancel Timer** does, keeping the recorded entries) and accepts the list, **No** leaves everything as it was.
- **Request MS Changes tooltip:** Removed the line about anyone typing "MS" being recorded live. Added a line explaining that the list is finalized 180 seconds after the timer ends and that only the Raid Leader can change it afterwards.
- **Finalize notice after accepting:** The `The MS change list will be finalized in N seconds...` chat notice is no longer shown when the timer ends or is cancelled. It now appears when the list is accepted (N is the time left in the 180-second window). The 120 and 60 second warnings are also only shown once the list has been accepted. The notice other users got when someone else's request ended no longer mentions finalizing.
- **ICC Lich King report:** The transition lines are now announced as `Hymn of Hope Phase 1: Name` and `Hymn of Hope Phase 2: Name`.
- **Debug logging on by default:** New installs start with debug logging on (existing saved settings are kept; use **Options** or `/ras debug on`).

## v0.9.5
- **General tab:** The **Target** / **Aura** label is wide enough now (it was cut off as "Tar...").
- **Stale names removed:** Saved picks (assignments, targets, manual tanks/healers) that name players who are not in your current group are now removed when you join or leave a group and after logging in, once the roster has settled. Names from previous groups no longer show up. Picks naming players who are still in the group are kept. Test mode data is not touched.
- **Test mode is solo-only:** Test mode can only be turned on or off while you are not in a raid (button, `/ras test`). The Options button is disabled with an explanation in a raid, and joining a raid with test mode on switches it off with a notice.
- **Peers tooltip shows modes:** The header peers tooltip now lists each member's mode next to their addon version: `[LEADER/ASSIST]`, `[READ-ONLY]` or `[SOLO]` (party), including your own.
- **Finalize List button:** The **Main Spec Changes** window has a **Finalize List** button. It finalizes the list immediately (instead of waiting for the 180 seconds), accepting pending changes first, and every peer then shows `MS List Finalized.`. Only the raid leader and assistants can use it, only in a raid, and only once the timer has ended or was cancelled. After it, only the raid leader can edit. The window is slightly taller to fit it.
- **Clear buttons after finalizing:** Once the MS list is finalized, **Clear this tab** (Pug Tools) and **Clear all tabs** no longer wipe the MS changes (a local notice says so; loot rules and everything else are still cleared). The per-row **X** (raid leader) still works, and leaving/joining a group still resets the list.

## v0.9.4
- **Finalize warnings:** While the 180-second finalize timer runs down, everyone in the raid gets a local chat notice at 120 and at 60 seconds left (`MS change list will be finalized in 120 seconds. After that only the Raid Leader can edit the list.`).
- **Finalized message for everyone:** Once the 180 seconds are over, the **Main Spec Changes** window shows **MS List Finalized.** / **Only the Raid Leader can edit the list.** to the raid leader, assistants and read-only peers alike, and the same line is printed once to local chat. Editing is unchanged: only the raid leader can still edit, add, clear, accept or start a new request.
- **Live list for all peers:** Whoever is editing the list (the leader/assistant who started the request, or any leader/assistant editing afterwards) now broadcasts it, so every addon user sees the same rows as they are detected, added, edited or cleared, plus whether the list is listening, closed or accepted. Open it with **Open MS Window** or `/ras ms`. Updates are debounced (about 0.6 s) and packed several entries per message to keep addon traffic low. Peers who join or reload get the current list when they announce themselves. The saved accepted list is not touched by live updates; only **Accept Changes** changes it.
- **General tab alignment:** The **Target** and **Aura** labels now share a fixed width, so the target dropdowns (Innervate, Focus Magic) and the Aura Mastery type dropdown line up in one column.

## v0.9.3
- **Pug Tools labels:** The **Loot** section heading is now **Loot Rules** and **Other tools** is now **Main Spec Changes**.
- **Aura Mastery type:** Every **Aura Mastery** row on General now has an **Aura** dropdown (**Shadow**, **Fire**, **Frost**) next to the Paladin. It is saved, synced to raiders, filled in test mode and announced as `Aura Mastery 1: Name (Shadow)`. The type is only announced together with a Paladin that is still in the raid. Older saved assignments keep working (no type set).
- **Cancel Timer keeps recorded changes:** If anything was detected, added, edited or cleared while the timer ran, cancelling now closes the list like a finished timer (no closing announcement is sent): the entries stay editable and **Accept Changes** becomes available, and the 180-second edit window starts. Cancelling with nothing recorded goes back to how things were before the request. Peers are told which of the two happened.
- **Add Raider during the timer:** The **Add Raider** dropdown (and the spec boxes and **X** buttons) are now usable by the raid leader/assistants while the timer is still running, so you can add people manually while watching chat. **Accept Changes** stays disabled until the timer has ended (or was cancelled with recorded changes).
- **Synchronized timer:** When a leader/assistant starts a request, every addon user in the group now gets the same countdown. It shows in the **Main Spec Changes** window ("Time left", with who is collecting) and in the status line on Pug Tools. Anyone who joins or reloads mid-timer is caught up when they announce themselves. Other users cannot edit the list while the timer runs. When it ends they get a local notice about the 180-second finalization.
- **Finalized after 180 seconds on every peer:** Previously a received accepted list counted as finalized the moment it arrived. Now the sender includes how long ago its timer ended, and each peer finalizes 180 seconds after that point (the synced timer end, or the cancel moment). Until then assistants can still edit and read-only users see "List is finalized in m:ss". Only the raid leader can edit afterwards, as before.

## v0.9.2
- **Leader-only after 180 seconds:** 180 seconds after the MS timer ends, only the raid leader can edit, add, clear or accept the MS list (unchanged from 0.9.1) and now also only the raid leader can start a new **Request MS Changes**. For assistants the button is disabled (tooltip explains why) and the command prints a notice. A new request by the leader opens a fresh 180-second window for everyone.
- **Promotion hand-over:** When you are promoted to raid leader, your addon asks the group for the current accepted MS list. The previous leader (for up to 10 minutes after losing leadership, even if they are no longer an assistant) and any assistants whisper it to you, and you get a chat notice when it arrives. Only the finalized (accepted) list is handed over, not unaccepted work in progress. Test mode and non-raid groups are not affected.

- **Request announcement:** Now reads `Post MS Changes in raid chat now! Use format: ms <spec>` (the addon still ignores its own announcement when detecting specs).
- **MS window after finalization:** Once the 180-second window is over, everyone except the raid leader sees "MS list finalized" with "The MS change list has been finalized. Only the Raid Leader can make changes to it." in the window (this also replaces the read-only text for synced raiders). The matching local chat notice uses the same wording.
- **Local notice:** When the MS timer ends, a local chat message says the list will be finalized after the edit window (180 seconds) and that only the raid leader can change it afterwards.

## v0.9.1
- **Paladin Buffs moved to General:** The four blessing dropdowns and **Post Buff Assignments** now live under a **Paladin Buffs** section on the **General** tab (saved picks are kept). **Announce assignments** on General reports them, **Clear this tab** on General clears them, and Pug Tools no longer has the section.
- **Roster - tanks:** A player assigned to one of **Main Tank**, **Main Assist** or **Third Tank** is removed from the other two tank dropdowns (this includes tanks picked up from `/mt` and `/ma`).
- **Section labels centered:** Section headings on every tab (and on the Pug Tools panel) are now centered.
- **Pug Tools - Loot:** The include-in-report checkbox now sits to the left of the **Edit Loot Rules** text box.
- **Request MS Changes:** No longer starts a countdown (or announces anything) when you are not in a group; it prints `You must be in a group to request MS changes.` instead. Test mode still works solo.
- **Post MS Changes:** The tooltip now previews the exact lines that will be sent (or says there is nothing accepted to post).
- **MS sync:** Clicking **Accept Changes** (and clearing MS changes) now pushes the accepted list to the group right away in its own small message block, flagged so receivers always apply it even if their local change counter is ahead. Outgoing sync lines are also paced a few per tick so a large full sync can no longer overrun the server's addon-message throttle and drop the last lines.
- **MS window:** The **Add Raider** dropdown only lists raiders who are not already in the Main Spec Changes list.
- **One request at a time:** When a raid leader/assistant starts a request, other addon users in the group are told and their **Request MS Changes** button is disabled (tooltip shows the time left) until that timer would end. Cancelling the timer releases them immediately.
- **Leader-only editing after 180 seconds:** For 180 seconds after the MS timer ends, the leader and assistants can edit, add, clear and accept entries. After that only the raid leader can; assistants see "Edit window ended: only the raid leader can edit now." (Clear this tab / Clear all tabs also leave the MS list alone for them.) An assistant who is promoted to raid leader can edit again. Starting a new request opens a fresh 180-second window. Users who only received a synced list are treated as past the window. Solo/party and test mode are not restricted.

## v0.9.0
- **Tooltip background texture fixed**
- **Pug Tools - MS change recorder:** The mock **Main Spec Changes** button is replaced by **Request MS Changes** with an adjustable **Timer (sec)** box (10-600, default 60, saved). Pressing it announces `Post MS Changes in raid chat now!`, opens the **Main Spec Changes** window and listens to `/raid` for the timer duration.
  - **Detection:** A raid message containing `MS` (any case) is recorded as that player's main spec change; the text after it is the spec (`MS Frost`, `ms: Holy`, `my ms is now Resto`). A player's latest message wins. Item links are stripped and specs are capped at 40 characters.
  - **MS window:** Shows the live countdown and the currently detected main spec changes.
  - **After the countdown:** `MS changes are closed.` is announced and the spec boxes become editable for the raid leader/assistant.
  - **Accept Changes** finalizes the list; editing any entry requires clicking it again.
  - **Reporting:** Accepted changes are included in **Announce assignments** on Pug Tools (new **Main Spec Changes** checkbox), as `Main Spec Changes: Name: Spec / Name: Spec` split across lines at about 240 characters. **Clear this tab** (Pug Tools) and **Clear all tabs** reset them.
  - **Repeat requests:** Starting another request keeps the existing entries; new messages only add to or edit them. Any added, changed, edited or cleared entry requires **Accept Changes** again (unchanged entries keep the list accepted).
  - **When MS changes are cleared:** Only when you join or leave a group, or with **Clear this tab** (Pug Tools), **Clear all tabs** or the per-row **X** button. Starting another request, closing the window or relogging never clears them. (Joining/leaving also cancels a running countdown; toggling test mode drops the mock session data without touching your saved accepted list.)
  - **Test mode:** Starting a request simulates raid chat from mock players so the whole flow can be tried solo (nothing is sent to the raid).

## v0.8.9
- **Mode tooltip:** The text under **Current Mode** is now a short reason: `Reason: Solo/Party`, `Reason: Raid leader/assist` or `Reason: NOT Raid leader/assist`. Test mode text is unchanged.
- **Roster tab:** **Announce assignments** is now disabled and greyed out on this tab (its tooltip says it is not available there).
- **General - Focus Magic:** New **Focus Magic** assignment (Mage only) with a **Target** dropdown. One row per Mage in the raid (uncapped), hidden when the raid has no Mage. Saved, synced, announced (`Focus Magic: Name -> Target`), filled in test mode and cleared like the other General entries.
- **Selectable report options:** The **General**, **ICC**, **RS** and **Pug Tools** tabs now have a checkbox in front of every option (assignment rows, the tank lines on ICC/RS, **Loot Rules** and the four **Paladin Buffs**). Only checked options are posted by **Announce assignments**, and the tooltip preview shows exactly the selected lines. A **Select all** checkbox above the options checks or clears every option on the tab. Everything is checked by default, the choice is saved, and the checkboxes are disabled in read-only mode. **Post Loot Rules** and **Post Buff Assignments** are explicit buttons and ignore the checkboxes.
- **Test mode roster:** The mock roster is now an ideal 25-player raid: 2 Death Knights, 4 Paladins, 3 Priests, 2 Shamans, 4 Druids, 2 Rogues, 2 Hunters, 3 Warriors and 3 Mages. The RS **Inside** / **Outside Mana Combo** rows now each get their own Priest and Shaman.

## v0.8.8
- **Pug Tools - Announce preview:** The announce text (and tooltip preview) now reads the loot rules straight from the **Edit Loot Rules** box, so the preview always shows what is typed there.
- **Test mode:** The two **Dispel/Hand of Freedom** boxes, **Outside Dispel Main** / **Backup** and the four **Paladin Buffs** dropdowns now each get different players.
- **Tooltip borders & backdrop:** Scoped solid black + gold border styling strictly to addon tooltips, hid custom tooltip textures on non-addon tooltips (`SetOwner` / `OnShow` / `OnHide`), restored `GameTooltip`'s original backdrop after addon tooltips close, re-applied styling after `GameTooltip:Show()`, and routed the **Main Spec Changes** tooltip through `ShowAddonTooltip`.

## v0.8.7
- **Pug Tools - Announce assignments:** Now also announces the loot rules (as `Loot Rules: <text>`, first line after the header) when any are entered, followed by the configured Paladin Buffs. The tooltip preview includes the loot rules line.

## v0.8.6
- **Pug Tools - Announce assignments:** The button now works on this tab. It posts the configured Paladin Buffs (one line per assigned buff, e.g. `Blessing of Kings: Name`) and skips unassigned slots and players who left. The tooltip shows the same preview as on other tabs. Loot rules are still posted with **Post Loot Rules**.
- **Pug Tools layout:** **Post Loot Rules** now sits just below the **Loot** label and **Post Buff Assignments** just below the **Paladin Buffs** label.
- **Clear this tab tooltip:** Now shows on every tab, not only Roster.
- **Test mode:** A player is now assigned to at most one instance of any spell (for example each **Aura Mastery**, **Holy Wrath** or **Hymn of Hope** slot gets a different player). If a spell has more instances than eligible players, the extra instances are left empty.

## v0.8.5
- **Pug Tools - Paladin Buffs:** The free-text box is gone. There is now one dropdown each for **Blessing of Kings**, **Blessing of Might**, **Blessing of Wisdom** and **Blessing of Sanctuary**, listing only Paladins. Picks are saved with the other assignments (synced to raiders, filled in test mode). **Post Buff Assignments** posts one line, e.g. `Paladin Buffs: Kings: A / Might: B`, skipping empty slots and players who left; it still shares the send cooldown and burst limit.
- **Clear this tab:** Now asks for confirmation (naming the tab) before clearing. On Pug Tools it clears the loot rules and the four paladin buffs. The Roster tooltip now reads "Tanks assigned automatically with /mt and /ma."
- **Clear all tabs:** Tooltip now reads "Tanks assigned automatically with /mt and /ma." The confirmation text mentions the paladin buffs.

## v0.8.4
- **RS Mana Combos layout:** The short **Hymn** / **MTT** labels to the left of the dropdowns are gone. Each column now has a single label (**Hymn of Hope**, **Mana Tide**) shown once above the first row instead of repeating on every row.
- **Clear all tabs:** New button to the right of **Clear this tab** that clears every tab's assignments, the Roster tanks/healers and the loot rules. It asks for confirmation with a warning first, and is disabled in read-only mode.
- **Send to button moved:** The **Send to** button now sits directly to the right of **Announce assignments**, followed by **Clear this tab** and **Clear all tabs**.
- **Raid warning header:** In `/raid` mode the report header is sent as a raid warning (`/rw`) with the text `[Check Raid Assignments In Chat]`; the rest of the report goes to raid chat. In `/rw` mode everything is still sent as raid warning.
- **Announce tooltip preview:** The preview now shows `[Check Raid Assignments In Chat]` as the first line when reporting to `/raid`, matching what is actually sent.
- **Pug Tools - Paladin Buffs:** New **Paladin Buffs** section under **Loot** with a text box (**Edit Buff Assignments**) and a **Post Buff Assignments** button to its right. It posts `Paladin Buffs: <text>` to the same channel as the loot rules (local chat in test mode), is limited to raid leader/assistant in a raid, and shares the send cooldown and burst limit. **Clear this tab** (on Pug Tools) and **Clear all tabs** also clear the buff text. **Other tools** moved down.
- **Options window:** The **Close** button now sits in line with (and the same width as) the other buttons instead of bottom-right, and the window is narrower (about 240 instead of 320) and slightly shorter.
- **Class-colored selections:** The name shown in a dropdown box after you pick a raider (and when saved picks load) now uses the raider's class color, matching the dropdown list.
- **Tank names colored:** Tank names in the **Tanks (set on Roster tab)** summary on the ICC and RS tabs now use class colors.
- **Roster tab tank notes:** Added "RS: Outside Main Tank, ICC: Main Tank" next to the **Main Tank** dropdown, "RS: Outside Adds Tank, ICC: Off Tank" next to the **Main Assist** dropdown and "RS: Inside Main Tank" next to the **Third Tank** dropdown. Removed the grey "Ruby Sanctum: Main Tank = ..." hint under **Raid Tanks**.
- **Mode indicator:** Removed the `[PARTY]` mode. Being in a 5-man party now shows `[SOLO]` (editing, sync and `/party` announcements work as before).
- **Hide unavailable options:** Rows and whole sections that nobody in the group can fill (for example **Hymn of Hope** with no Priest, **Innervate** with no Druid, dispels with no eligible class) are now hidden instead of shown empty. In Mana Combos, the **Hymn of Hope** column is hidden without a Priest and the **Mana Tide** column without a Shaman. If nothing on a tab can be filled, it shows "No eligible raiders in the raid for this tab." Saved picks are kept.
- **Button tooltips fixed:** The tooltips on the bottom-row buttons (**Announce assignments**, **Clear this tab**, **Clear all tabs**, **Send to**, **Options**) and the Options window buttons work again. The addon was showing an empty tooltip before filling it in, which made the client hide it.
- **Announce tooltip:** Made the **Announce assignments** tooltip more robust: a failure while building the preview is logged and no longer prevents the tooltip from showing, and the solid tooltip style is re-applied after it is shown.
- **Test mode fix:** Fixed `table index is nil` when enabling test mode (the Mana Combo class list was defined after it was first used, so the Mana Combo rows had no class filter).

## v0.8.3
- **Addon peers tooltip & Options placement:**
  - Hovering over the **Addon peers in group** header text now displays a tooltip listing group peers and their addon versions.
  - Moved the **Peers** button from the main window's bottom-right bar into the **Options** window.
- **Solid color tooltips:** Applied an opaque black background and gold border to addon tooltips so ElvUI or skinning themes do not make them transparent.
- **ICC tab updates:** Renamed **Main Assist** on the ICC tab to **Off Tank**.
- **RS tab updates:**
  - Renamed **Inside Tank** on the RS tab to **Inside Main Tank**.
  - Added **Inside Mana Combo** and **Outside Mana Combo**, each with two dropdowns (**Hymn of Hope** for Priests and **Mana Tide Totem** for Shamans).

## v0.8.2
- **ICC Transition & Valkyr updates:**
  - Renamed `"Lich King - Transition phase"` to `"Lich King - Transition Phase 1"` and added a **Hymn of Hope** (`PRIEST`) dropdown (`hymn_p1`).
  - Renamed `"Lich King - Valkyrs"` to `"Lich King - Valkyr Stuns"`.
  - Added `"Lich King - Transition Phase 2"` with a **Hymn of Hope** (`PRIEST`) dropdown (`hymn_p2`).

## v0.8.1
- **Solid black backgrounds (ElvUI fix):** Replaced transparent/skinned backdrop layers with an explicit solid black background texture (`0, 0, 0, 1`) on the main window, **Options** window, **Peers** window, and **Debug Log** window.
- **Mode indicator tooltip:** Hovering over the title bar mode indicator (`[SOLO]`, `[PARTY]`, `[LEADER/ASSIST]`, `[READ-ONLY]`, `[TEST MODE]`) now shows a tooltip explaining the available modes and why you are currently in your active mode.
- **RS tab Paladin filter:** **1st Dispel/Hand of Freedom** and **2nd Dispel/Hand of Freedom** on the Ruby Sanctum tab now list Paladins only.
- **Options window first-click fix:** Fixed the **Options** button sometimes requiring two clicks to open when first created.
- **Peers counter & window improvements:**
  - The main window's **Addon peers in group** counter now counts all group members running `RaidAssignments` (including yourself).
  - Removed the timestamp column from the **Peers** window so only the peer's **Player** name and **Version** are displayed.
  - Peer names in the **Peers** window are now colored by class.
  - Added a 5-second cooldown to the **Ping Peers** button to reduce addon message spam.
- **Live group-join mode refresh:** Joining or leaving a party/raid while the window is open now reliably updates the active mode indicator and read-only/editable controls.

## v0.8.0 - Options window, Addon Peers window, Read-Only mode & Sync
- **Options window:** Added a new **Options** button in the bottom-right row (and `/ras options`) that opens the **RaidAssignments Options** window (`RaidAssignmentsOptionsFrame`).
- **Relocated controls:** Moved the **Test mode**, **Debug**, and **Log** buttons out of the main window's bottom row and into the **Options** window.
- **Addon Peers window:** Added a new **Peers** button next to **Options** (and `/ras peers`) that opens `RaidAssignmentsPeersFrame`, listing detected `RaidAssignments` peers in your party/raid along with their addon version and last update timestamp (`YYYY-MM-DD HH:MM:SS` and relative seconds ago), plus a **Ping Peers** button. Use `/ras peers list` for a chat summary.
- **Read-only mode & live sync:** In a raid, only the raid leader or an assistant (`[LEADER/ASSIST]`) can modify assignments, change the announcement channel, clear tabs, or send reports; other raid members operate in `[READ-ONLY]` mode and receive synced assignments automatically over the `RA` addon message channel (`/ras sync`).
- **Burst spam protection:** Added a sliding window limit of max 4 chat sends per 30 seconds in addition to the 5-second send cooldown.

## v0.7.0
- The window title now shows the addon version (read from the `.toc`), for example `RaidAssignments v0.7.0`.
- Added a "Made for <SoulShatter> on Warmane: Icecrown." footer at the bottom of the window.
- The **Announce assignments** tooltip now previews the lines that will be sent to chat (the first 15, then "... and N more"), alongside the line count and spam warning.
- Tabs at the top now sit flush against each other instead of having gaps between them.
- Narrowed the window from 740 to 690 to remove dead space on the right; the bottom-row buttons are slightly narrower to fit.

## v0.6.4
- New **General** tab (after Roster) holding the general raid assignments: Innervate, Aura Mastery and Divine Sacrifice. They moved off the ICC tab; saved picks are kept. The ICC tab now has the Main Tank/Main Assist summary and the Lich King sections.

## v0.6.3
- Removed the bottom-right Close button (use the X in the top corner).
- Moved the **Test mode** and **Debug** buttons to the bottom row, next to **Log**. The window is slightly wider (740) to fit them.

## v0.6.2
- The short slash command is now `/ras` (was `/ra`). `/raidassignments` and `/raidassign` are unchanged.

## v0.6.1
- Spam protection (part 1): **Announce assignments** and **Post Loot Rules** share a 5 second cooldown. The buttons are disabled and show "Wait Ns" while it runs.
- The **Announce assignments** tooltip shows how many lines will be sent and a red warning when that is more than 10.

## v0.6.0
- **Debug logging:** new **Debug: ON/OFF** button (header) or `/ras debug [on|off|echo]`. While on, the addon records tab changes, dropdown selections, roster/group changes, test mode toggles, announcement attempts and every line sent. Errors (for example a failed `SendChatMessage`) are always recorded. The log keeps the last 300 lines, is saved between sessions, and opens in a scrollable, copyable window via the **Log** button or `/ras log` (`/ras log clear` empties it). `/ras debug echo` also prints each line to the chat frame.
- **Announcement channel:** new **Send to: /raid | /rw** button (also `/ras channel raid|rw`). `/rw` posts as a raid warning. In a raid, posting requires raid leader or assistant; otherwise (or when solo) the report is printed to your local chat frame. Parties always use `/party`. The choice is saved. The same rule applies to **Post Loot Rules**.

## v0.5.1
- Ruby Sanctum: renamed the inside dispel slots to "1st Dispel/Hand of Freedom" and "2nd Dispel/Hand of Freedom" (announcements use the new names; saved picks are kept).
- ICC: Hand of Salvation now allows up to 5 slots (one per Paladin in the raid).
- Roster tab announcement now reads "Main Tank: <name>" and "Main Assist: <name>" without the /mt and /ma commands.

## v0.5.0
- Tab order is now Roster, ICC, RS, Pug Tools.
- Section headings for ICC groups are always shown. When no raider of the needed class is in the raid, the heading shows "No eligible raiders in the raid."
- Ruby Sanctum: "Judgement of Light" renamed to "Inside Judgement of Light".
- Roster tab: new Healers section with 6 dropdowns (Priest, Paladin, Druid, Shaman). Not used for anything yet. Test mode fills them.
- New Pug Tools tab: **Edit Loot Rules** text box with a **Post Loot Rules** button (local chat in test mode, otherwise raid chat, leader/assistant only), and a mock **Main Spec Changes** button.

## v0.4.0
- Hand of Salvation slots are now dynamic: one per Paladin in the raid (max 2); hidden when there are none.
- Test mode now fills every field (all dynamic slots, targets and tanks) from the mock roster.
- Removed the announcement preview window. In test mode the report prints to your local chat frame.
- All dropdowns are sized to fit the longest possible character name (12 characters).
- Test mode is switched off every time you log in; leftover test data is discarded.
- ICC tab now shows Main Tank and Main Assist (from the Roster tab) read-only, and includes them in the announcement.

## v0.3.13
- Fixed `attempt to call global 'UnitIsRaidLeader' (a nil value)` when announcing: that function does not exist in 3.3.5a. Leader/assistant status is now read from the raid roster rank.
- Announce now checks for assignments first and prints "Nothing has been assigned on this tab" to chat when there is nothing to send (also in test mode, instead of opening an empty preview).

## v0.3.12
- Test mode now pre-fills a sample set of assignments and tanks with fake names (some slots left empty) each time it is turned on.
- Test mode uses its own storage, so fake picks never overwrite or mix with your real saved assignments and tanks; turning test mode off restores your real ones.

## v0.3.11
- Announcements now post to `/raid` chat instead of raid warning (still limited to raid leader/assistant).

## v0.3.10
- **Announce assignments** now only opens the preview window in test mode. Outside test mode it posts to chat, and in a raid only if you are raid leader or assistant; otherwise it prints a local notice and sends nothing. Solo or empty tabs also print a local notice instead of erroring.

## v0.3.9
- Dynamic ICC slots: the number of slots follows how many raiders of the matching class are in the raid, up to a cap. Innervate (Druids, uncapped), Aura Mastery (Paladins, max 4), Divine Sacrifice (Paladins, max 3), Hymn of Hope (Priests, max 3), Holy Wrath (Paladins, max 4). Sections with no eligible class are hidden. Saved picks in hidden slots are kept.
- Announcements skip assigned players who are no longer in the roster.
- Roster tab: tooltip on **Clear this tab** explains it does not reset tanks assigned via `/mt` and `/ma`.

## v0.3.8
- Roster tab: Main Tank, Main Assist, and Third Tank dropdowns now list only tank-capable classes (Warrior, Paladin, Death Knight, Druid).
- Renamed "Tank Class" to **Third Tank** and made it a player dropdown. For Ruby Sanctum: Main Tank = outside tank, Main Assist = outside adds tank, Third Tank = inside tank.
- Ruby Sanctum tab no longer has its own tank dropdowns; it shows the Roster tab tanks read-only and includes them in its announcement.
- Condensed layout: shorter rows, tighter section spacing, smaller window.
- Fixed live-roster class detection (now uses the English class token from `GetRaidRosterInfo`), so class filters and class colors work in a real raid.

## v0.3.7
- Sorted dropdown roster entries first by class, then alphabetically by player name.
- Renamed Ruby Sanctum tank and dispeller slots and added a Paladin `Judgement of Light` assignment.
- Replaced individual Misdirection/Tricks rows under Raging Spirits with `Raging Spirits (1,3)` and `Raging Spirits (2,4)` Rogue/Hunter pair dropdowns formatted as `Raging Spirits (1,3): <raider1name>, <raider2name>` and `Raging Spirits (2,4): <raider3name>, <raider4name>`.

## v0.3.6
- Added a `Roster` tab with 3 tank selection dropdowns: `/mt` (`MAINTANK`) with override support, `/ma` (`MAINASSIST`) with override support, and a tank-capable classes dropdown (`Warrior`, `Paladin`, `Death Knight`, `Druid`).

## v0.3.5
- Filtered the Target dropdowns for Misdirection 1 & 2 and Tricks of the Trade 1 & 2 to only display tank classes (Warrior, Paladin, Death Knight, Druid).

## v0.3.4
- Filtered spell/role assignment dropdowns to only display raiders whose class can perform the spell or role, while keeping Target dropdowns open to the full roster.

## v0.3.3
- Formatted announcement reports to output a `[RaidAssignments]` header followed by one line per assigned item and `Raging Spirits Wave 1` / `Raging Spirits Wave 2` lines (`Misdirection` + `Tricks of the Trade`).

## v0.3.2
- Updated announcement reports to omit unassigned slots and skip sections with no assigned raiders.

## v0.3.1
- Cleaned up chat reports: sends one compact message per assignment section, groups unassigned slots together, and splits long sections only between assignments.

## v0.3.0
- Fixed live announcements failing with `SendChatMessage(): Invalid escape code` by replacing the literal pipe separator with a plain-text hyphen separator.

## v0.2.9
- Fixed the announcement preview scroll frame failing in WoW 3.3.5a by assigning the `UIPanelScrollFrameTemplate` frame a global name.

## v0.2.8 - Announcement preview fix
- Removed the unsupported `EditBox:GetStringHeight()` call.
- Size the preview scroll child using the generated announcement line count.
- Corrected the preview line separator to use actual newline characters.

## v0.2.7 - Class-colored dropdowns
- Player names in assignment and target dropdown menus now use their WoW class colors.
- Players without a recognized class color fall back to white.

## v0.2.6 - Tab organization
- Removed the separate Lich King tab. All Lich King assignments now appear as clearly labeled sections under the ICC tab.
- The addon automatically maps a previously saved active tab of `LK` to `ICC`.

## v0.2.5 - Tab template fix
- Give ICC, LK, and RS tab buttons unique global names. The WotLK 3.3.5a `CharacterFrameTabButtonTemplate` requires named buttons for its `OnShow` handler.

## v0.2.4 - Fixes
- Give each dropdown a unique global frame name, required by the WotLK 3.3.5a UIDropDownMenu template.
- Reparent retired row frames/font strings to UIParent instead of nil during roster/tab rebuilds.

## v0.2.3 - Packaging correction
Removed the remaining `DialogBorderTemplate` reference from the actual Lua source.

## v0.2.2 - 3.3.5a border compatibility fix
Replaced the unavailable `DialogBorderTemplate` inheritance with four simple border textures supported by the 3.3.5a UI API.

## v0.2.1 - Slash command fix
Use `/raidassignments` or `/raidassign` to open/close the window. `/ras` remains as a short alias, but another addon may already claim that short command. Use `/raidassignments test` or `/raidassign test` to toggle test mode.

## v0.2.0 - Test mode
- Click **Test mode: OFF/ON** in the addon window, or type `/ras test`.
- Loads a built-in 25-player mock roster with varied classes, even when solo.
- Assignment dropdowns use the mock names while test mode is enabled.
- **Announce assignments** prints the report to your local chat frame instead of sending it, so test reports cannot accidentally reach the raid.
- Test mode is always OFF after logging in. Turn it off to restore the live group roster and normal chat announcements.

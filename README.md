# RaidAssignments (WotLK 3.3.5a)

Standalone raid assignment manager for Wrath of the Lich King clients (Interface 30300). Pick who handles each raid cooldown or role from your current raid, sync assignments across raid leaders/assistants, and announce the result to raid chat in one click. It only works in raid groups: outside a raid (solo or in a party) the window shows only the **Join a raid to use RaidAssignments** banner and the **Options** button; every other control is hidden. Test mode, Debug, Log and Peers stay reachable from **Options**.

**Current build:** `0.9.13-mstester` (adds the **Spec Match Tester**, the Pug Tools **Loot Changer**, **PallyPower** integration, the read-only info screen, `[LEADER]` / `[ASSIST]` modes and the accept-based MS finalize countdown; see the [CHANGELOG](CHANGELOG.md)).

## Table of Contents
- [Install](#install)
- [Main window header](#main-window-header)
- [Tabs](#tabs)
  - [Roster](#roster)
  - [General](#general)
  - [ICC](#icc)
  - [RS (Ruby Sanctum)](#rs-ruby-sanctum)
  - [Pug Tools](#pug-tools)
- [Main spec changes](#main-spec-changes)
- [Choosing what gets reported](#choosing-what-gets-reported)
- [How assignments work](#how-assignments-work)
- [Permissions, Sync & Peers](#permissions-sync--peers)
- [Announcing](#announcing)
- [Options, Test mode & Debug logging](#options-test-mode--debug-logging)
- [Slash commands](#slash-commands)
- [Changelog](#changelog)
- [Screenshots](#screenshots)

## Install
1. Extract the `RaidAssignments` folder into `World of Warcraft/Interface/AddOns/`.
2. Enable **RaidAssignments** on the character selection AddOns screen.
3. In game, type `/ras`, `/raidassign` or `/raidassignments` to open or close the window.

## Main window header
Top row: title (version, raid size/difficulty tag, mode tag) on the left; **Clear all tabs**, **Preview** and **Refresh** on the right (**Clear all tabs** asks for confirmation and is disabled in read-only mode; **Preview** is only shown to the leader and assistants and opens the raid summary exactly as read-only members see it). Second row: `Roster: N` and `Peers: N`. Below that: the tabs and, on the right, the master **Select all** checkbox.

## Tabs

### Roster
- **Main Tank**, **Main Assist** and **Third Tank** dropdowns, limited to tank-capable classes (Warrior, Paladin, Death Knight, Druid). Main Tank and Main Assist follow `/mt` (`MAINTANK`) and `/ma` (`MAINASSIST`) and can be overridden manually. A player picked for one tank slot no longer appears in the other two tank dropdowns.
- **Healers**: 6 dropdowns (Priest, Paladin, Druid, Shaman). Not used for anything yet.
- **Announce assignments** is disabled on this tab.
- **Clear this tab** resets the tab's picks after a confirmation. It does not reset tanks assigned via `/mt` and `/ma`.
- **Clear all tabs** (header, left of **Refresh**; **Clear this tab** stays on the bottom bar) resets every tab and the loot rules after a confirmation warning.
- Once the MS list is **finalized**, neither clear button touches the MS changes (see [Main spec changes](#main-spec-changes)).

### General
**Paladin Buffs** come first, then the general raid cooldowns. A **Post General Assignments** button sits under the **General raid assignments** heading and posts every spell below it; each spell (Innervate, Focus Magic, Aura Mastery, Divine Sacrifice) also has its own **Post** button on its first row, so one click announces all slots of that spell. They post checked options only.

General raid cooldowns: **Innervate** (with recipient target), **Focus Magic** (Mage, with recipient target), **Aura Mastery** (with an **Aura** type: **Shadow**, **Fire** or **Frost**, announced as `Aura Mastery 1: Name (Shadow)`) and **Divine Sacrifice**.
- **Paladin Buffs** (top of the tab): one dropdown each for **Blessing of Kings**, **Blessing of Might**, **Blessing of Wisdom** and **Blessing of Sanctuary** (Paladins only), with a **Post Buff Assignments** button left of the heading (its tooltip previews the exact line that will be posted). Hidden when the raid has no Paladin.
- **Sync to PallyPower** (next to **Post Buff Assignments**): pushes the Paladin Buffs above into the PallyPower addon and broadcasts them to the paladins in the raid. Each assigned Paladin gets their blessing on every class that can use it (Might and Wisdom skip classes that cannot); raid Paladins without a buff here are cleared in PallyPower; **Aura Mastery** picks (Shadow/Fire/Frost) are pushed as that Paladin's PallyPower aura. Leader or assistant only, in a raid, out of combat, with PallyPower loaded and not in test mode. After a push the button is disabled for 10 seconds (the tooltip shows the cooldown); PP Auto-Sync pushes during the cooldown are combined into one push when it ends. The tooltip warns when PallyPower is not installed (or installed but disabled / not loaded) on your computer, and lists raid Paladins where PallyPower was not detected. The **Refresh** button beside it asks the raid's PallyPower users to report in again (20 second cooldown); its tooltip shows who is still not detected and updates live while you hover. A Paladin already used for one buff is not offered in the other buff dropdowns.

### ICC
Each section heading is followed, on the line under it and flush left, by a **Select All** checkbox and its own **Post** button. There is no combined ICC report; the master **Select all** on the tab row checks or clears every option on the tab, and the bottom **Announce assignments** button is disabled here.
- Main Tank and Off Tank (from Roster Main Assist), shown read-only from the Roster tab, with **Select All** / **Post Tanks**.
- **Lady Deathwhisper**: **Divine Intervention** (Paladin, up to 4 slots; target: Rogue or Druid) and **Tricks of the Trade at Start** (Rogue; target: anyone in the raid). Spec is not detectable, so the Divine Intervention target list shows all Rogues and Druids.
- **Valithria Dreamwalker**: **Focus Magic** (Mage; target: healer classes Priest, Paladin, Druid, Shaman).
- Lich King sections: **Raging Spirits (1,3)** and **Raging Spirits (2,4)** (Rogue/Hunter pairs), **Lich King - Transition Phase 1** (**Hymn of Hope**, Priest; announced as `Hymn of Hope Phase 1: Name`), **Lich King - Valkyr Stuns** (**Holy Wrath**, Paladin), **Lich King - Transition Phase 2** (**Hymn of Hope**, Priest; announced as `Hymn of Hope Phase 2: Name`) and **Hand of Salvation** (with target).

### RS (Ruby Sanctum)
Each section (tanks, **Dispellers**, **Paladin Buffs**, **Mana Combos**) has a heading in the same format as ICC (label, then **Select All** checkbox and **Post** button on the line under it); the master **Select all** and **Announce assignments** still work on this tab.
- Outside Main Tank, Outside Adds Tank and Inside Main Tank, shown read-only from the Roster tab (Main Tank, Main Assist and Third Tank) and included in the announcement.
- **Outside Dispel Main** and **Outside Dispel Backup** (dispeller classes: Priest, Paladin, Shaman, Druid, Mage).
- **1st Dispel / Hand of Freedom**, **2nd Dispel / Hand of Freedom** and **Inside Judgement of Light** (Paladin only).
- **Inside Mana Combo** and **Outside Mana Combo**: two dropdowns each (**Hymn of Hope** for Priest and **Mana Tide** for Shaman), with one label per column above the first row. A column is hidden when the raid has no Priest or no Shaman.

### Pug Tools
- **Loot Rules** section: **Edit Loot Rules** text box with a **Post Loot Rules** button. Typing makes a draft: an **Accept** button appears below the box. Enter, clicking **Accept**, or simply leaving the box (clicking elsewhere, switching tabs, closing the window) confirms the text and syncs it to every addon user in the raid (read-only users see it but cannot edit); Escape cancels the draft. **Post Loot Rules** and **Announce assignments** accept a pending draft first.
- **Announce assignments** works on this tab and reports the loot rules and accepted main spec changes.
- **Main Spec Changes** section (MS change recorder): **Request MS Changes** with a **Timer (sec)** box, **Post MS Changes** (its tooltip previews the lines that will be sent) and an **Open MS Window** button. See [Main spec changes](#main-spec-changes).
- **Loot Changer** section (below Main Spec Changes; shown last on the tab). Settings are saved on your computer and are not synced; only the **raid leader** can change the loot method (a WoW rule), so the swap options, delays, thresholds, master looter and raid filter are locked for everyone else. The **auto loot** options (checkbox, quality filter, blacklist) can be edited by the raid leader or the current master looter. Controls lock or unlock again when the roster, raid leader or loot method changes (test mode unlocks everything):
  - **Swap to Master Looter**: pick the **Master looter** from the raid roster dropdown and set how many seconds after boss combat starts the loot method switches to Master Looter (0 - 120). If the boss dies before the delay is over, it switches right away so the loot is already master loot. If no master looter is selected (or the selected character is not in the raid), the **raid leader** becomes Master Looter. An optional **Loot threshold** (click to cycle Don't change / Uncommon / Rare / Epic; the button is colored to match) is applied one second after the swap.
  - **Swap to Group Loot after combat**: switches back to Group Loot this many seconds after boss combat ends (0 - 300), with its own optional loot threshold. Boss combat ends when all tracked bosses are dead, or after a wipe when nobody in the raid is in combat any more. Starting a new boss pull cancels a pending swap.
  - **Auto loot boss items**: when you are the Master Looter, a loot window opened in a raid after a boss fight (up to 20 minutes later, so boss chests work) or on a boss corpse is emptied for you: items are given to you and coins are taken. Hold **Shift** while opening the loot to skip it. **Quest items** are never handed out by the master looter, so they are looted normally for you and are not subject to the quality filter (the blacklist still applies to them). Two filters control the rest: **Auto loot these item qualities** (Poor / Common / Uncommon / Rare / Epic+; unticked qualities stay in the window) and **Never auto loot these items** (a blacklist: shift-click an item into the box or type an item ID, then **Add**; **X** removes an entry; the first 8 are shown, each with its icon and quality color). The blacklist starts with Shadowfrost Shard, Fragment of Val'anyr, Festergut's Acidic Blood and Rotface's Acidic Blood; remove any of them with **X** and they stay removed. Skipped items stay in the loot window for you to handle by hand. Turn it on on the master looter's own computer; it works for anyone, not only the leader. It does nothing in other loot modes.
  - **Only in these raids**: tick Icecrown Citadel, Ruby Sanctum, Ulduar and/or Naxxramas to limit the swaps and auto loot to those raids. With none ticked it works in any raid. It matches the English raid names.
  - A line at the bottom shows the current loot method and master looter. Boss fights are detected inside raid instances through the boss frame units (boss1 - boss4), with a fallback for encounters that do not fill them (an in-combat `worldboss` unit that is your target, target of target, focus, mouseover or a raid member's target); nothing happens in test mode.

## Main spec changes
1. On **Pug Tools**, set **Timer (sec)** and press **Request MS Changes** (raid leader/assistant, in a raid). `Post MS Changes in raid chat now! Use format: ms <spec>` is announced.
2. While the timer runs, `/raid` messages with a standalone `MS` (any case) plus a spec are recorded, e.g. `MS Frost`, `ms: Holy`, `my ms is now Resto`. Filler words between `MS` and the spec (`is`, `now`, `to`, `changed`, `switching`, `playing`, `spec`, ...) are skipped. A player's latest message wins.
   - **Spec matching:** the text is matched against the **spec candidate list**, limited to the sender's class (plus candidates set to **Any Class**). A match records the candidate's display name, so `ms boomy` from a Druid becomes `Balance` and `ms ret` from a Paladin becomes `Retribution`; the longest and exact matches win (`frost tank` over `frost`). With no match, the typed text is kept as is (up to 40 characters).
   - **Plain words:** a message that is exactly a known spec or alias for the sender's class (`ret`, `resto shaman`, `boomkin`) is recorded without `MS`. It can only add a raider or update an entry it added itself; it never replaces an `ms <spec>` entry, a manual edit or an entry carried over from an earlier request.
   - **Spec List** (button in the **Main Spec Changes** window) opens **Editable Spec Candidates**: one row per candidate with its class, **Display Spec** and comma-separated **Matched Words / Phrases**. Edit a row (Enter or clicking away saves it), remove it with **X**, add one with the class dropdown, the two boxes and **Add Spec**, or **Reset Defaults**. The list is sorted by class when the editor closes, is saved on this computer and is not synced, so it matters on the client that runs the request. The defaults cover every class except Hunter.
   - **Spec Match Tester** (Options > **Spec Tester**, available to everyone): pick a sender class, type a message, and see `Matched: <spec>` or `Not matched`. It only checks its own box (not chat) and records nothing. Its **Spec List** button opens the candidate list.
3. The **Main Spec Changes** window (**Open MS Window** or `/ras ms`) shows the countdown and each raider (class color) with their spec, live. Countdown and list sync to every addon user (peers see it read-only). During the timer, leader/assistants can already **Add Raider** and edit or clear entries.
4. When the timer ends, `MS changes are closed.` is announced and **Accept Changes** becomes available. **Cancel Timer** does the same without the announcement if anything was recorded; otherwise it just restores the previous state. During the timer, **Accept Changes** (once something is recorded) asks whether to cancel it early.
5. **Finalize countdown:** the list is finalized only after it is accepted. The countdown starts when **Accept Changes** is clicked (default 180 seconds; set it with **Finalize (sec)** next to **Post MS Changes**, 30 - 600). Until it ends, leader and assistants can edit; an edit stops the countdown and it starts again on the next accept. An unaccepted list is never finalized. The length and the countdown are synced, so every peer finalizes at the same moment. The leader and assistants get chat warnings at 120 and 60 seconds left (when the countdown is longer than that) and `MS List Finalized. Only the Raid Leader can edit the list.`; read-only members get a single notice once the list has been accepted and finalized. From then on only the raid leader (assistants once promoted) can edit or start a request. A newly promoted leader automatically receives the accepted list.
6. Each row has an **X** to clear that entry. **Add Raider** lists only raiders not already listed. Any edit, clear or detected change requires accepting again. Accepting syncs the list immediately and shows a "will be finalized in N seconds" notice.
7. Only one request runs at a time: other users' **Request MS Changes** stays disabled until it ends or is cancelled.
8. Requesting again keeps existing entries. MS changes are cleared only when you join/leave a raid, by **Clear this tab** (Pug Tools), **Clear all tabs**, or a row's **X**. Once finalized, the clear-tab buttons leave them alone (the leader's **X** still works).
9. **Finalize List** (MS window; leader/assistants in a raid) finalizes immediately, accepting pending changes first. Leaders and assistants see who did it. If the leader later edits a finalized list and accepts, the changes are shown in local chat (`Finalized MS List edited by Name: Changed: ...`) for the leader, assistants and read-only raiders (who also get `MS List Finalized (edited by Name).`), not posted to raid chat, and everywhere the list shows as **MS List Finalized (edited)**.
10. Accepted changes are posted by **Announce assignments** (Pug Tools, **Main Spec Changes** checkbox) or **Post MS Changes**.

## Choosing what gets reported
- On the General, ICC, RS and Pug Tools tabs every option has a checkbox in front of it (assignment rows, the Paladin Buffs on General, the tank lines on ICC/RS and Loot Rules). Only checked options are included when you press **Announce assignments**, and the tooltip preview shows exactly those lines.
- The **Select all** checkbox on the tab row checks or clears every option on the current tab (on ICC and RS each section also has its own **Select All**).
- Everything is checked by default and the selection is saved. The checkboxes are disabled in read-only mode. **Post Loot Rules** and **Post Buff Assignments** always post what their button says.

## How assignments work
- Dropdowns list the current raid roster, sorted by class and then name, with names in class colors.
- Each assignment dropdown only shows classes that can perform the spell or role. Target dropdowns show the full roster, except where a target is class-limited (Divine Intervention, Tricks of the Trade, Valithria Focus Magic).
- Where the number of slots depends on the raid, it follows how many raiders of the matching class are present, up to a cap:

  | Assignment | Class | Max slots |
  |---|---|---|
  | Innervate | Druid | uncapped (targets: mana classes only) |
  | Focus Magic | Mage | uncapped |
  | Focus Magic (Valithria) | Mage | uncapped |
  | Divine Intervention | Paladin | 4 |
  | Tricks of the Trade | Rogue | uncapped |
  | Aura Mastery | Paladin | 4 |
  | Divine Sacrifice | Paladin | 3 |
  | Hymn of Hope | Priest | 3 |
  | Holy Wrath | Paladin | 4 |
  | Hand of Salvation | Paladin | 5 |

  Options that no one in the group can provide (for example Hymn of Hope with no Priest) are hidden, along with their section heading. A tab with nothing available shows "No eligible raiders in the raid for this tab." Picks in hidden slots are kept.
- Assignments are saved in `RaidAssignmentsDB` and kept across logins and reloads. Joining a raid (including converting a party to a raid) starts fresh: assignments, tanks and loot rules are cleared (like **Clear all tabs**; settings are kept) and the raid's current settings are requested from its leader/assistants. `/ras restore` (raid leader/assistant, inside a raid) brings back what was cleared last. Players who leave mid-raid are hidden (dropdowns show unassigned) and skipped when announcing. Outside a raid nothing shows as assigned (use Test mode to preview).

## Permissions, Sync & Peers
- **Mode indicator & read-only mode:** The title bar shows the raid size and difficulty (`[10N]`, `[25N]`, `[10H]` or `[25H]`, with **N** in green and **H** in red, hidden outside a raid) followed by your current mode (`[NO RAID]`, `[LEADER]`, `[ASSIST]`, `[READ-ONLY]`, or `[TEST MODE]`) — hover over the mode for a short reason for your current mode and a list of all modes. Inside a raid instance the size/difficulty is the instance's own setting (including the ICC / RS heroic toggle, matching the minimap difficulty flag), otherwise your raid difficulty setting; it updates when either changes. Old 20/40-player raids show just their size. Hover over the size/difficulty tag for a tooltip with `Size: 25 man (Heroic)`, the **Raid Leader**, the **Raid Assist** list (class colored; the first 4, then `+N more`), a small delimiter line, the **Loot Mode** (`Master Looter (Name)` for master loot, the name in class color) and, for the raid leader and the master looter only, two lines, **Auto Master Loot** and **Auto Group Loot**, each shown as green `ON` / red `OFF` (your own Loot Changer settings), followed by **Auto Loot Boss** (`ON` / `OFF`, whether **Auto loot boss items** is ticked on this computer, shown to everyone). In test mode the tag shows `[25H]` with clearly marked example data from the mock roster. The `Roster: N` and `Peers: N` labels sit on a second line under the title. When in a raid, only the raid leader (`[LEADER]`) or an assistant (`[ASSIST]`) can edit assignments, loot rules and MS changes, change the announcement channel, clear tabs, or announce to chat. The two differ in three places: only the **leader** can change the loot method and thresholds (the whole **Loot Changer** is locked for assistants) and edit the MS list after it is finalized; an assistant can edit MS changes only until the list is finalized. Other raid members see `[READ-ONLY]` and automatically receive live assignment updates pushed by leaders/assistants. In read-only mode the tabs and buttons are replaced by a read-only **info screen** (only **Refresh** and **Options** remain) showing: **Raid info** (raid size and difficulty, leader, assistants, loot mode and the **Loot rules** text), **Main spec changes** (the accepted list, hidden until one is accepted) and **Assignments** (only what is configured on the General, ICC and RS tabs, with class-colored names; empty slots and unused sections are hidden). A **Your Assignments** button (in the Assignments selector, left of General) lists below it only what you are assigned to in General and the current raid. Assignments that need a target or aura type are only shown and reported once every field is filled in. The ICC / RS tab lock follows the **raid leader's** instance (announced by the leader's client), not your own zone. Read-only members only get MS notices when the list has been accepted and finalized, and when it is edited afterwards (the change line plus `MS List Finalized (edited by Name).`). After a loading screen every client asks the leader for its instance again, so the lock stays right after zoning. It updates live as leaders/assistants change things. Outside a raid (solo or in a party) the mode is `[NO RAID]` and the main window is disabled.
- **Addon Peers:** The main window header (second line, next to `Roster`) displays how many *other* `RaidAssignments` users are in your current raid, so it reads `Peers: 0` when nobody else has the addon (green once at least one is detected). Hover over it to see yourself (marked `(you)`) and the other peers, their addon versions and the mode each one is in (`[LEADER]`, `[ASSIST]` or `[READ-ONLY]`). Open **Options** (`RaidAssignments Options`) to access the **Peers** window or type `/ras peers`. Click **Ping Peers** (5-second cooldown) to refresh. Use `/ras peers list` to print detected peers to chat.
- **Sync:** Leaders/assistants push changes to the group. Syncs carry a revision and a line count: an incomplete or older sync is discarded, a sync is ignored while you have an unsent edit, and an empty sync never replaces existing data unless it is a deliberate Clear. A client that joins a raid asks for its current settings, and leaders/assistants holding data answer (the leader first). If two people edit at the same moment, one edit wins on every client. Everyone should run the same version.

## Announcing
- ICC encounters, ICC and RS tanks, the RS sections and the General spell groups post with their own buttons (checked options only, same cooldown). Encounter, tank and General posts start with a `[RaidAssignments] <name>` line; single-spell posts have no header.
- **Announce assignments** (all tabs except Roster and ICC) posts a `[RaidAssignments]` header followed by one line per assigned item. Unassigned slots, empty sections and players who have left the raid are skipped.
- Use the **Send to** button (or `/ras channel raid|rw`) to choose `/raid` or `/rw` (raid warning). In `/raid` mode the header is sent as a raid warning reading `[Check Raid Assignments In Chat]` and the rest goes to raid chat. The choice is saved.
- In a raid, posting requires raid leader or assistant. Otherwise the report is printed to your local chat frame and nothing is sent.
- **Spam protection:** **Announce assignments** and **Post Loot Rules** share a 1-second cooldown. The announce tooltip shows how many lines will be sent, previews the first 15 of them, and shows a red warning above 10.

## Options, Test mode & Debug logging
**Options** (bottom-right, or `/ras options`) opens a window with:
- **Test mode** (`/ras test`): A mock 25-player roster (2 DK, 4 Paladin, 3 Priest, 2 Shaman, 4 Druid, 2 Rogue, 2 Hunter, 3 Warrior, 3 Mage) with every field filled with fake picks, even outside a raid. Reports and loot rules print locally. Uses separate storage, so real data is untouched. Only while not in a raid: joining a raid switches it off, and it is always off after login.
- **Debug logging** (`/ras debug [on|off|echo]`): On by default. Always available, including outside a raid. Logs tab changes, picks, roster changes, test mode, announcements, sync events and every line sent. Loot Changer events (boss combat start/end, loot method and threshold swaps, auto loot, setting changes) are logged too. Errors, rejected syncs and applied syncs are always logged. `echo` also prints to chat.
- **Log** (`/ras log`): Scrollable, copyable viewer (last 300 lines, kept across sessions). `/ras log clear` empties it.
- **Peers** (`/ras peers`): Addon Peers window with detected peers and versions.
- **PP Auto-Sync**: Off by default. When on, assignments are pushed to PallyPower automatically whenever a Paladin Buff or Aura Mastery dropdown changes, a tab is cleared, or synced assignments arrive (leaders/assistants only, same conditions as the button). Note that it clears PallyPower slots of raid Paladins that have no buff here.

All windows remember their position; `/ras resetpos` clears it.

## Slash commands

| Command | Action |
|---|---|
| `/ras`, `/raidassign`, `/raidassignments` | Open or close the window |
| `/ras options` | Open or close the Options window |
| `/ras peers [list]` | Open the Addon Peers window (or print peers to chat with `list`) |
| `/ras ms` | Open the Main Spec Changes window |
| `/ras sync` | Force-push your assignments (leader/assist) or request sync (read-only) |
| `/ras restore` | Restore what was cleared when you last joined a raid (leader/assistant, inside a raid) |
| `/ras resetpos` | Clear saved window positions |
| `/ras test` | Toggle test mode |
| `/ras debug [on\|off\|echo]` | Control debug logging |
| `/ras log` / `/ras log clear` | Open or clear the log |
| `/ras channel raid\|rw` | Choose the announcement channel |

`/raidassign` and `/raidassignments` accept the same subcommands as `/ras`. Outside a raid, `/ras channel`, `ms`, `sync` and `restore` only print a notice.

## Changelog
See [CHANGELOG.md](CHANGELOG.md) for the version history.

## Screenshots

<table>
  <tr>
    <td width="50%"><a href="screenshots/ras1.png"><img src="screenshots/ras1.png" alt="RaidAssignments screenshot 1" width="100%"></a></td>
    <td width="50%"><a href="screenshots/ras2.png"><img src="screenshots/ras2.png" alt="RaidAssignments screenshot 2" width="100%"></a></td>
  </tr>
  <tr>
    <td width="50%"><a href="screenshots/ras3.png"><img src="screenshots/ras3.png" alt="RaidAssignments screenshot 3" width="100%"></a></td>
    <td width="50%"><a href="screenshots/ras4.png"><img src="screenshots/ras4.png" alt="RaidAssignments screenshot 4" width="100%"></a></td>
  </tr>
  <tr>
    <td width="50%"><a href="screenshots/ras5.png"><img src="screenshots/ras5.png" alt="RaidAssignments screenshot 5" width="100%"></a></td>
    <td width="50%"><a href="screenshots/ras6.png"><img src="screenshots/ras6.png" alt="RaidAssignments screenshot 6" width="100%"></a></td>
  </tr>
  <tr>
    <td width="50%"><a href="screenshots/ras7.png"><img src="screenshots/ras7.png" alt="RaidAssignments screenshot 7" width="100%"></a></td>
    <td width="50%"><a href="screenshots/ras8.png"><img src="screenshots/ras8.png" alt="RaidAssignments screenshot 8" width="100%"></a></td>
  </tr>
  <tr>
    <td width="50%"><a href="screenshots/ras9.png"><img src="screenshots/ras9.png" alt="RaidAssignments screenshot 9" width="100%"></a></td>
    <td width="50%"></td>
  </tr>
</table>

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
- **Paladin Buffs** (hidden if the raid has no Paladin): pick a Paladin for Kings, Might, Wisdom and Sanctuary. A Paladin can only hold one buff. **Post Buff Assignments** posts them (the tooltip previews the line).
- **Sync to PallyPower** pushes these buffs, plus Aura Mastery auras, into PallyPower for the raid's Paladins. It is for leaders and assistants only, works out of combat with PallyPower loaded, and has a 10 s cooldown. The tooltip lists Paladins without PallyPower, and the **Refresh** button next to it checks them again (20 s cooldown).
- **Raid cooldowns:** Innervate (with target), Focus Magic (with target), Aura Mastery (with a Shadow/Fire/Frost aura) and Divine Sacrifice.
- **Post General Assignments** posts all the cooldowns, and each spell has its own **Post** button. Only checked options are posted.

### ICC (Icecrown Citadel)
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
- **Loot Changer** (last section). Settings are saved locally and not synced. Only the raid leader can change loot method settings; the master looter can also change the auto loot settings.
  - **Swap to Master Looter** switches to Master Looter 0–120 s after a boss pull, or right away if the boss dies first. The new looter is the player you pick (default: the leader). You can also set a loot threshold.
  - **Swap to Group Loot after combat** switches back 0–300 s after a kill or wipe, with its own optional threshold. A new pull cancels a pending swap.
  - **Auto loot boss items:** when you are Master Looter, boss loot (corpse, or a chest up to 20 min after the kill) goes to you automatically. You can filter by quality and add items to a blacklist (shift-click or item ID). Shadowfrost Shard, Fragment of Val'anyr and both Acidic Bloods are blacklisted by default. Quest items are looted normally, and holding Shift skips auto loot.
  - **Only in these raids** limits the Loot Changer to ICC, RS, Ulduar and/or Naxxramas. With none ticked, it works in any raid.
  - A status line shows the current loot method and master looter. Nothing happens in test mode.
- **Loot Tracker** (last section): **Open Loot Tracker** opens a window with a **History** dropdown of the last 10 raids, a timestamped list of that raid's kills, and the loot of the selected kill with who received each item. Addon users in the raid share what they recorded, so everyone ends up with the same history (no duplicates, several copies of one item are kept); emblems and BoE items from trash are skipped. **Share with raid** turns the sync with other addon users off (`/ras loot share on|off`); **Track drops** turns recording off and **Clear selected** clears the chosen kill.
- **DKP** (next to the Loot Tracker button): a DKP system that can replace QDKP and stays compatible with it. **Open DKP** opens the **DKP Manager** (raid award, boss kill award with per-boss amounts, decay, options) and from there the **DKP Roster** with three tabs. **Roster:** raid / guild / externals / standby with sortable Net / Total / Spent / Hours and 7-day columns; select a player for **Award +**, **Spend -**, **ZeroSum**, standby, **Change data** (alt / unalt, edit values) and their recent log. **Log:** every change grouped (a raid award, boss kill, decay or zerosum is one row), with **Undo entry**, **Undo whole group** and **Export**. **Bidding:** the leader or an assistant pastes an item and runs **Start bid**, **Call outbids**, **Call rolls**, **Set winner**, then charges the winner. Raiders say `50` / `bid all` for a plain bid, `25 roll` or `roll 25` for a roll offer (they pay 25 if a roll decides it) and `roll` to join the offer. A higher bid cancels a roll offer. When rolls are called anyone with enough DKP can `/roll` without confirming in chat; highest roll wins at the roll price. Guild members' DKP are stored in the guild note in QDKP's format (`Net:120 Tot:300 Hrs:12`; alts' notes hold their main's name), so QDKP users see the same numbers; if QDKP_V2 is loaded it does the reading and writing instead. Writing needs the guild right to edit the chosen note. Officers share the log and externals in the raid. Commands: `/ras dkp [roster|log|<player>|post [N]|charge|award|raid|zerosum|decay raid\|guild <pct>|undo|alt <alt> <main>|unalt|ext add\|remove|standby add\|remove\|clear|boss|bid [item]|bid outbid\|rolls\|winner\|reroll\|charge\|cancel|set|notes|source|loot|query|announce|sync|status]`.

## Main spec changes
1. **Request:** On **Pug Tools**, set **Timer (sec)** and press **Request MS Changes** (leader/assistant). The raid is asked to post `ms <spec>`.
2. **Recording:** While the timer runs, raid chat messages like `MS Frost` or `my ms is now Resto` are recorded, and a player's latest message wins. Specs are matched within the sender's class (`ms boomy` → Balance); unmatched text is kept as typed. A message that is only a spec name (`ret`) also counts, but it never overwrites an `ms` entry or a manual edit.
3. **Spec list:** **Spec List** (in the MS window) edits the spec names and aliases used for matching. It is saved locally and not synced. **Options > Spec Tester** lets anyone test a message against it.
4. **MS window** (**Open MS Window** or `/ras ms`) shows the countdown and list live to every addon user. Leaders and assistants can **Add Raider**, edit entries, or clear them with **X**.
5. **Accept & finalize:** After the timer ends (or **Cancel Timer**), click **Accept Changes**. This starts the finalize countdown (**Finalize (sec)**, 30–600, default 180). Any edit stops the countdown until the list is accepted again, and **Finalize List** finalizes immediately. After that, only the raid leader can edit, and edits show as **MS List Finalized (edited)**.
6. **Post:** **Post MS Changes** or **Announce assignments** posts the accepted list.
7. Only one request runs at a time. Entries are kept between requests and cleared only by joining or leaving a raid, a clear-tab button (not once the list is finalized), or **X**.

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
- **Modes:** The title shows the raid size/difficulty (e.g. `[25H]`) and your mode. Hover over either for details (leader, assistants, loot mode, Loot Changer status).

  | Mode | What you can do |
  |---|---|
  | `[LEADER]` | Everything, including the Loot Changer and editing a finalized MS list |
  | `[ASSIST]` | Edit assignments, loot rules and MS changes (until finalized), and announce |
  | `[READ-ONLY]` | View a read-only info screen with raid info, loot rules, the accepted MS list, assignments and **Your Assignments** |
  | `[NO RAID]` | Nothing; only **Options** is available |
  | `[TEST MODE]` | Use a mock raid (see [Options](#options-test-mode--debug-logging)) |

  The ICC/RS tab lock follows the raid leader's instance.
- **Peers:** `Peers: N` counts the other addon users in the raid; hover for their versions and modes. **Options > Peers** or `/ras peers` opens the Peers window (**Ping Peers** refreshes it).
- **Sync:** Leader and assistant changes are pushed to everyone live, and outdated or incomplete syncs are ignored. Clients that join request the current settings. Everyone should run the same version.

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
| `/ras loot [N\|on\|off\|clear\|sync\|status\|share on\|share off]` | Open the Loot Tracker window; or with a number print the last N drops to chat; or turn tracking on/off; clear the records; or `sync` to ask the raid for missed drops |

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

# RaidAssignments (WotLK 3.3.5a)

Standalone raid assignment manager for Wrath of the Lich King clients (Interface 30300). Pick who handles each raid cooldown or role from your current group, sync assignments across raid leaders/assistants, and announce the result to raid chat in one click.

## Table of Contents
- [Install](#install)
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

## Tabs

### Roster
- **Main Tank**, **Main Assist** and **Third Tank** dropdowns, limited to tank-capable classes (Warrior, Paladin, Death Knight, Druid). Main Tank and Main Assist follow `/mt` (`MAINTANK`) and `/ma` (`MAINASSIST`) and can be overridden manually.
- **Healers**: 6 dropdowns (Priest, Paladin, Druid, Shaman). Not used for anything yet.
- **Announce assignments** is disabled on this tab.
- **Clear this tab** resets the tab's picks after a confirmation. It does not reset tanks assigned via `/mt` and `/ma`.
- **Clear all tabs** (next to **Clear this tab**) resets every tab and the loot rules after a confirmation warning.

### General
General raid cooldowns: **Innervate** (with recipient target), **Focus Magic** (Mage, with recipient target), **Aura Mastery** and **Divine Sacrifice**.

### ICC
- Main Tank and Off Tank (from Roster Main Assist), shown read-only from the Roster tab and included in the announcement.
- Lich King sections: **Raging Spirits (1,3)** and **Raging Spirits (2,4)** (Rogue/Hunter pairs), **Lich King - Transition Phase 1** (**Hymn of Hope**, Priest), **Lich King - Valkyr Stuns** (**Holy Wrath**, Paladin), **Lich King - Transition Phase 2** (**Hymn of Hope**, Priest) and **Hand of Salvation** (with target).

### RS (Ruby Sanctum)
- Outside Main Tank, Outside Adds Tank and Inside Main Tank, shown read-only from the Roster tab (Main Tank, Main Assist and Third Tank) and included in the announcement.
- **Outside Dispel Main** and **Outside Dispel Backup** (dispeller classes: Priest, Paladin, Shaman, Druid, Mage).
- **1st Dispel/Hand of Freedom**, **2nd Dispel/Hand of Freedom** and **Inside Judgement of Light** (Paladin only).
- **Inside Mana Combo** and **Outside Mana Combo**: two dropdowns each (**Hymn of Hope** for Priest and **Mana Tide** for Shaman), with one label per column above the first row. A column is hidden when the raid has no Priest or no Shaman.

### Pug Tools
- **Edit Loot Rules** text box with a **Post Loot Rules** button.
- **Paladin Buffs**: one dropdown each for **Blessing of Kings**, **Blessing of Might**, **Blessing of Wisdom** and **Blessing of Sanctuary** (Paladins only), with a **Post Buff Assignments** button.
- **Announce assignments** works on this tab and reports the configured paladin buffs.
- **MS change recorder:** **Request MS Changes** with a **Timer (sec)** box and an **Open MS Window** button. See [Main spec changes](#main-spec-changes).

## Main spec changes
1. On **Pug Tools**, set **Timer (sec)** and press **Request MS Changes** (raid leader/assistant only). `Post MS Changes in raid chat now!` is announced.
2. For the timer length the addon watches `/raid`. A message with a standalone `MS` (any case) followed by the spec is recorded, e.g. `MS Frost`, `ms: Holy`, `my ms is now Resto`. The latest message from a player wins.
3. The **Main Spec Changes** window shows the countdown and each detected raider (class color, left) with their spec (right), live.
4. When the timer ends, `MS changes are closed.` is announced and the spec boxes become editable. Each row has an **X** button to clear that entry. Click **Accept Changes** to finalize; editing, clearing or detecting any change requires accepting again.
5. Requesting again keeps the existing entries; new messages only add or edit entries. MS changes are only cleared when you join/leave a group or with **Clear this tab** (Pug Tools), **Clear all tabs** or a row's **X**.
6. Accepted changes are posted by **Announce assignments** on Pug Tools (checkbox **Main Spec Changes**). `/ras ms` reopens the window.

## Choosing what gets reported
- On the General, ICC, RS and Pug Tools tabs every option has a checkbox in front of it (assignment rows, the tank lines on ICC/RS, Loot Rules and the Paladin Buffs). Only checked options are included when you press **Announce assignments**, and the tooltip preview shows exactly those lines.
- The **Select all** checkbox above the options checks or clears every option on the current tab.
- Everything is checked by default and the selection is saved. The checkboxes are disabled in read-only mode. **Post Loot Rules** and **Post Buff Assignments** always post what their button says.

## How assignments work
- Dropdowns list the current group/raid roster, sorted by class and then name, with names in class colors.
- Each assignment dropdown only shows classes that can perform the spell or role. Target dropdowns show the full roster.
- Where the number of slots depends on the raid, it follows how many raiders of the matching class are present, up to a cap:

  | Assignment | Class | Max slots |
  |---|---|---|
  | Innervate | Druid | uncapped |
  | Focus Magic | Mage | uncapped |
  | Aura Mastery | Paladin | 4 |
  | Divine Sacrifice | Paladin | 3 |
  | Hymn of Hope | Priest | 3 |
  | Holy Wrath | Paladin | 4 |
  | Hand of Salvation | Paladin | 5 |

  Options that no one in the group can provide (for example Hymn of Hope with no Priest) are hidden, along with their section heading. A tab with nothing available shows "No eligible raiders in the raid for this tab." Picks in hidden slots are kept.
- Assignments are saved in `RaidAssignmentsDB`.

## Permissions, Sync & Peers
- **Mode indicator & read-only mode:** The title bar displays your current mode (`[SOLO]`, `[LEADER/ASSIST]`, `[READ-ONLY]`, or `[TEST MODE]`) — hover over it for a short reason for your current mode and a list of all modes. When in a raid, only the raid leader or an assistant (`[LEADER/ASSIST]`) can edit assignments, change the announcement channel, clear tabs, or announce to chat. Other raid members see `[READ-ONLY]` and automatically receive live assignment updates pushed by leaders/assistants.
- **Addon Peers:** The main window header displays the total count of `RaidAssignments` users in your current party/raid (including yourself) — hover over it to see peers and their addon versions. Open **Options** (`RaidAssignments Options`) to access the **Peers** window or type `/ras peers`. Click **Ping Peers** (5-second cooldown) to refresh. Use `/ras peers list` to print detected peers to chat.

## Announcing
- **Announce assignments** posts a `[RaidAssignments]` header followed by one line per assigned item. Unassigned slots, empty sections and players who have left the raid are skipped.
- Use the **Send to** button (or `/ras channel raid|rw`) to choose `/raid` or `/rw` (raid warning). In `/raid` mode the header is sent as a raid warning reading `[Check Raid Assignments In Chat]` and the rest goes to raid chat. Parties always use `/party`. The choice is saved.
- In a raid, posting requires raid leader or assistant. Otherwise, or when solo, the report is printed to your local chat frame and nothing is sent.
- **Spam protection:** **Announce assignments** and **Post Loot Rules** share a 5-second cooldown and a sliding burst limit of 4 sends per 30 seconds. The announce tooltip shows how many lines will be sent, previews the first 15 of them, and shows a red warning above 10.

## Options, Test mode & Debug logging
Click **Options** in the bottom-right row (or type `/ras options`) to open the **RaidAssignments Options** window containing:
- **Test mode** (or `/ras test`): Loads a built-in 25-player mock roster (2 DK, 4 Paladin, 3 Priest, 2 Shaman, 4 Druid, 2 Rogue, 2 Hunter, 3 Warrior, 3 Mage) and fills every field with fake picks, even when solo. Reports and loot rules print to your local chat frame instead of being sent. Uses separate storage, so your real assignments and tanks are never touched. Always off after logging in.
- **Debug logging** (or `/ras debug [on|off|echo]`): Records tab changes, dropdown selections, roster changes, test mode toggles, announcement attempts, sync events, and every line sent. Errors are always recorded. `echo` also prints each line to the chat frame.
- **Log** (or `/ras log`): Opens the scrollable, copyable debug log viewer (keeps the last 300 lines across sessions). `/ras log clear` empties it.
- **Peers** (or `/ras peers`): Opens the Addon Peers window listing detected peers and their versions.

## Slash commands

| Command | Action |
|---|---|
| `/ras`, `/raidassign`, `/raidassignments` | Open or close the window |
| `/ras options` | Open or close the Options window |
| `/ras peers [list]` | Open the Addon Peers window (or print peers to chat with `list`) |
| `/ras ms` | Open the Main Spec Changes window |
| `/ras sync` | Push assignments (leader/assist) or request sync (read-only) |
| `/ras test` | Toggle test mode |
| `/ras debug [on\|off\|echo]` | Control debug logging |
| `/ras log` / `/ras log clear` | Open or clear the log |
| `/ras channel raid\|rw` | Choose the announcement channel |

`/raidassign` and `/raidassignments` accept the same subcommands as `/ras`.

## Changelog
See [CHANGELOG.md](CHANGELOG.md) for the version history.

## Screenshots

![RaidAssignments screenshot 1](screenshots/ras1.png)

![RaidAssignments screenshot 2](screenshots/ras2.png)

![RaidAssignments screenshot 3](screenshots/ras3.png)

![RaidAssignments screenshot 4](screenshots/ras4.png)

![RaidAssignments screenshot 5](screenshots/ras5.png)

![RaidAssignments screenshot 6](screenshots/ras6.png)

![RaidAssignments screenshot 7](screenshots/ras7.png)

![RaidAssignments screenshot 8](screenshots/ras8.png)

![RaidAssignments screenshot 9](screenshots/ras9.png)

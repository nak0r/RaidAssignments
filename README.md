# RaidAssignments (WotLK 3.3.5a)

Standalone raid assignment manager for Wrath of the Lich King clients (Interface 30300). Pick who handles each raid cooldown or role from your current group, then announce the result to raid chat in one click.

## Install
1. Extract the `RaidAssignments` folder into `World of Warcraft/Interface/AddOns/`.
2. Enable **RaidAssignments** on the character selection AddOns screen.
3. In game, type `/ras`, `/raidassign` or `/raidassignments` to open or close the window.

## Tabs

### Roster
- **Main Tank**, **Main Assist** and **Third Tank** dropdowns, limited to tank-capable classes (Warrior, Paladin, Death Knight, Druid). Main Tank and Main Assist follow `/mt` (`MAINTANK`) and `/ma` (`MAINASSIST`) and can be overridden manually.
- **Healers**: 6 dropdowns (Priest, Paladin, Druid, Shaman). Not used for anything yet.
- **Clear this tab** resets the tab's picks. It does not reset tanks assigned via `/mt` and `/ma`.

### General
General raid cooldowns: **Innervate** (with recipient target), **Aura Mastery** and **Divine Sacrifice**.

### ICC
- Main Tank and Main Assist, shown read-only from the Roster tab and included in the announcement.
- Lich King sections: **Raging Spirits (1,3)** and **Raging Spirits (2,4)** (Rogue/Hunter pairs), **Hymn of Hope**, **Holy Wrath** and **Hand of Salvation** (with target).

### RS (Ruby Sanctum)
- Outside tank, outside adds tank and inside tank, shown read-only from the Roster tab (Main Tank, Main Assist and Third Tank) and included in the announcement.
- **Outside Dispel Main**, **Outside Dispel Backup**, **1st Dispel/Hand of Freedom**, **2nd Dispel/Hand of Freedom** and **Inside Judgement of Light** (Paladin).

### Pug Tools
- **Edit Loot Rules** text box with a **Post Loot Rules** button.
- A mock **Main Spec Changes** button (placeholder).

## How assignments work
- Dropdowns list the current group/raid roster, sorted by class and then name, with names in class colors.
- Each assignment dropdown only shows classes that can perform the spell or role. Target dropdowns show the full roster.
- Where the number of slots depends on the raid, it follows how many raiders of the matching class are present, up to a cap:

  | Assignment | Class | Max slots |
  |---|---|---|
  | Innervate | Druid | uncapped |
  | Aura Mastery | Paladin | 4 |
  | Divine Sacrifice | Paladin | 3 |
  | Hymn of Hope | Priest | 3 |
  | Holy Wrath | Paladin | 4 |
  | Hand of Salvation | Paladin | 5 |

  Sections with no eligible raiders show "No eligible raiders in the raid." Picks in hidden slots are kept.
- Assignments are saved in `RaidAssignmentsDB`.

## Announcing
- **Announce assignments** posts a `[RaidAssignments]` header followed by one line per assigned item. Unassigned slots, empty sections and players who have left the raid are skipped.
- Use the **Send to** button (or `/ras channel raid|rw`) to choose `/raid` or `/rw` (raid warning). Parties always use `/party`. The choice is saved.
- In a raid, posting requires raid leader or assistant. Otherwise, or when solo, the report is printed to your local chat frame and nothing is sent.
- Spam protection: **Announce assignments** and **Post Loot Rules** share a 5 second cooldown. The announce tooltip shows how many lines will be sent, previews the first 15 of them, and shows a red warning above 10.

## Test mode
Click **Test mode** in the bottom row or type `/ras test`.
- Loads a built-in 25-player mock roster and fills every field with fake picks, even when solo.
- Reports and loot rules print to your local chat frame instead of being sent.
- Uses separate storage, so your real assignments and tanks are never touched. Turning it off restores them.
- Always off after logging in. Leftover test data is discarded.

## Debug logging
- Toggle with the **Debug** button or `/ras debug [on|off|echo]`. While on, the addon records tab changes, dropdown selections, roster changes, test mode toggles, announcement attempts and every line sent. Errors are always recorded. `echo` also prints each line to the chat frame.
- Open the log with the **Log** button or `/ras log`. It is scrollable and copyable. `/ras log clear` empties it.
- The log keeps the last 300 lines and is saved between sessions.

## Slash commands

| Command | Action |
|---|---|
| `/ras`, `/raidassign`, `/raidassignments` | Open or close the window |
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

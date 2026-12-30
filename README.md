# RaidAssignments (WotLK 3.3.5a)

Standalone raid assignment manager for Wrath of the Lich King clients (Interface 30300). Pick who handles each raid cooldown or role from your current raid, sync assignments across raid leaders/assistants, and announce the result to raid chat in one click. It only works in raid groups: outside a raid (solo or in a party) the window shows only the **Join a raid to use RaidAssignments** banner and the **Options** button; every other control is hidden. Test mode, Debug, Log and Peers stay reachable from **Options**, and the widget and minimap button (see [Widget & minimap button](#widget--minimap-button)) still work.

**Current build:** `0.9.17-synctest` (built on `0.9.16-widgettest-default`): sync fixes (syncs handled during combat) and popout buttons for Post, Pug Tools, MS Changes and Only Flasks; see the [CHANGELOG](CHANGELOG.md).

## Table of Contents
- [Install](#install)
- [Main window header](#main-window-header)
- [Tabs](#tabs)
  - [Roster](#roster)
  - [General](#general)
  - [ICC](#icc)
  - [RS (Ruby Sanctum)](#rs-ruby-sanctum)
  - [Pug Tools](#pug-tools)
- [Widget & minimap button](#widget--minimap-button)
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
Every section has its own **Select All** checkbox and **Post** button (flush left under its heading) — there is no combined ICC report, and **Announce assignments** is disabled on this tab. The master **Select all** on the tab row still checks or clears every option.

- **Tanks:** Main Tank and Off Tank (= Roster Main Assist), read-only from the Roster tab (with **Post Tanks**).
- **Lady Deathwhisper**
  - **Divine Intervention** — Paladin (up to 4); targets: Rogue or Druid (all of them; spec isn't detectable from the roster).
  - **Tricks of the Trade at Start** — Rogue; target: anyone in the raid.
- **Valithria Dreamwalker**
  - **Focus Magic** — Mage; target: healer classes (Priest, Paladin, Druid, Shaman).
- **Lich King**
  - **Raging Spirits (1,3)** and **(2,4)** — Rogue/Hunter pairs.
  - **Transition Phase 1 / 2** — **Hymn of Hope** (Priest), announced as `Hymn of Hope Phase 1/2: Name`.
  - **Valkyr Stuns** — **Holy Wrath** (Paladin).
  - **Hand of Salvation** — Paladin (with target).

### RS (Ruby Sanctum)
Every section has its own **Select All** checkbox and **Post** button (flush left under its heading), as on ICC. Unlike ICC, the master **Select all** and **Announce assignments** still work on this tab.

- **Tanks:** Outside Main Tank, Outside Adds Tank and Inside Main Tank (= Roster Main Tank, Main Assist and Third Tank), read-only and included in the announcement.
- **Dispellers**
  - **Outside Dispel Main / Backup** — Priest, Paladin, Shaman, Druid or Mage.
  - **1st / 2nd Dispel / Hand of Freedom** — Paladin.
- **Paladin Buffs**
  - **Inside Judgement of Light** — Paladin.
- **Mana Combos**
  - **Inside / Outside Mana Combo** — **Hymn of Hope** (Priest) + **Mana Tide** (Shaman); a column is hidden without a Priest or Shaman.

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
- **Loot Tracker** (last section): **Open Loot Tracker** opens a window with a **History** dropdown of the last 10 raids, a timestamped list of that raid's kills, and the loot of the selected kill with who received each item. Addon users in the raid share what they recorded, so everyone ends up with the same history (no duplicates, several copies of one item are kept); emblems are skipped, and so are BoE items, gems and recipes unless seen on a boss corpse. The Gunship Battle and Valithria Dreamwalker count as kills although no boss dies (English client). **Share with raid** turns the sync with other addon users off (`/ras loot share on|off`); **Track drops** turns recording off and **Clear selected** clears the chosen kill and **Clear raid** clears every kill of the raid picked in History.
- **DKP** (next to the Loot Tracker button): a DKP system that can replace QDKP and stays compatible with it. **Open DKP** opens the **DKP Manager** (Roster, Log, Bidding, Options, raid **Award**, **Decay...**, **Post top 15**, **Refresh notes**, **Export...**, **Snapshots...**). **Roster:** raid / guild / externals / standby with sortable Net / Total / Spent columns; the guild list folds alts under their main and sorts ranks in guild order. Select a player for **Award +**, **Spend -**, **ZeroSum**, standby, **Change data** (alt / unalt, edit values) and their recent log. **Log:** every change grouped (a raid award, decay or zerosum is one row), with **Undo entry**, **Undo whole group** and **Export**. **Bidding** has two modes, switched with `/ras dkp bid mode offer|rules`.
  - **Bidding, roll offer:** the leader or an assistant pastes an item and runs **Start bid**, **Call outbids**, **Call rolls**, **Set winner**, then charges the winner. Raiders say `50` / `bid all` for a plain bid, `25 roll` or `roll 25` for a roll offer (they pay 25 if a roll decides it) and `roll` to join the offer. A higher bid cancels a roll offer. When rolls are called anyone with enough DKP can `/roll` without confirming in chat; highest roll wins at the roll price.
  - **Bidding, keyword rules** (like QDKP's bid manager): raiders bid by saying a keyword in raid chat or by whisper. Each rule line is `keywords | value=<formula> | dkp=<formula> | min= | max= | eligible=`, with variables such as `$n` (the number said), `$net`, `$total`, `$spent`, `$roll`, `$minbid`, `$higherbid1` and `$mintowin`. Presets: **Plain bids**, **Second price**, **Ni Karma**, **Need / greed**. Steps: **Start**, **Last call**, **Set winner** (countdown), a tie roll among equal top values when needed, then **Charge**. The rules editor (`/ras dkp bid rules`) has a test box that shows what a message would do.
  - **Whisper queries** (off by default, `/ras dkp whisper on|off`): anyone can whisper `?dkp` / `!dkp` (own DKP), `?dkp <name>` and `?log [name]`; answers come back by whisper. If QDKP answers its own whispers, only the `!` forms are answered here.
  - **Export** (`/ras dkp export`): standings (raid / guild / everyone) or the filtered log, as plain text, CSV or an HTML table, to copy out.
  - **Snapshots:** up to 5 saved copies of everyone's total and spent, taken automatically before a guild decay or a restore (`/ras dkp backup [label] | backups | restore <n>`). A restore is one logged group, so **Undo whole group** reverts it.
  - **Storage:** guild members' DKP are stored in the guild note in QDKP's format (`Net:120 Tot:300`; a `Hrs:` value already in a note is kept, hours are not tracked; alts' notes hold their main's name in the first word), so QDKP users see the same numbers. If QDKP_V2 is loaded it does the reading and writing instead: raid awards and zerosums need a running QDKP session, guild decays are refused during one, and guild members QDKP does not list are refused. Writing needs the guild right to edit the chosen note. Officers share the log and externals in the raid.
  - **Commands:** `/ras dkp [roster|log|<player>|post [N]|charge|award|raid|zerosum|decay raid\|guild <pct>|undo|alt <alt> <main>|unalt|ext add\|remove|standby add\|remove\|clear|bid [item]|bid outbid\|lastcall\|rolls\|winner\|reroll\|charge\|cancel\|mode\|rules|whisper|export|backup|backups|restore|notes|source|loot|query|announce|sync|status]`.

## Widget & minimap button
Open the addon from the on-screen logo widget or the minimap-edge button (both shown by default; settings in **Options > Widget** or `/ras widget`, saved locally and not synced).

- **Widget:** drag to move (unless locked); position/scale saved. Left-click: a small tabbed assignments popup in a raid/test mode (any rank; main window outside a raid) — **Assignments** shows only your assignments (your blessings and your current-raid lines), **Raid** shows leader/assistant (when there are any)/loot mode and rules on top and the current raid's assignments below when ICC/RS is detected. It opens beside the widget logo the first time, then remembers its last location and tab (drag it by the title strip to move it; `/ras resetpos` clears the saved spot), with a border in the configured window border colour. Its button row: **Post** (the Post tab, with one button per configured assignment; hover for the chat lines, right-click to open that assignment in the main window and scroll to it) and **Pug Tools** and **MS Changes** (the main spec list) and **OF** (Only Flasks, when that addon is loaded). Post, Pug Tools and OF are for raid leaders and assistants. Click the widget again, the close button or Escape to close it; it stays current as assignments sync in. Middle-click: main window; right-click: Widget settings. The widget stays on top of all addon windows; the windows themselves stack cleanly (newest/clicked on top), except the read-only popup under the widget.
- **Minimap button:** drag around the edge (angle saved; round/square maps). Left-click: main window; right-click: Options. Works independently of the widget.
- **Settings:** tabbed (**Widget** / **Colours**, remembered; the window resizes per tab). Widget tab: Enable, Lock position, Only show in raids (default on), Hide in combat, Show minimap button; Scale 50%–200%; logo set and Style previews. Colours tab: Logo, Glow and Window border colours, Hover effect. Reset (on/unlocked/100%/centred — keeps style, logo and colours) stays on both tabs.
- **Logo:** Default crown (no dark/light variant) or Guild SoulShatter (dark/light Style). Shared by both buttons, each with its own style; existing users start on Default. Missing guild files (`img\guild\`) disable Guild (fallback: Default) until restored and the UI is reloaded.
- **Hover & colours:** Glow / Brighten / Grow + glow / None. Logo and Glow colour: Default (original / set accent), Class or Custom. Window border colour (all addon windows): Logo (selected logo colour), Class or Custom.
- **Animations:** play once on first appearance after login/reload and when a logo is picked (Guild: random of Streak / Neon write-on / Ember ignite). **Test** in Widget settings showcases colours, effects and animations and saves nothing.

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
  | `[READ-ONLY]` | View a read-only info screen with raid info, loot rules, the accepted MS list, assignments and **Your Assignments**; left-clicking the widget pops the small assignments window out of it instead of opening the main window |
  | `[NO RAID]` | Nothing in the main window; **Options**, the widget and the minimap button still work (see [Widget & minimap button](#widget--minimap-button)) |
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
- **Widget** (`/ras widget`): settings for the on-screen logo widget and minimap button — show/hide, lock, raids-only, hide in combat, logo (Default crown or Guild), dark/light style, scale, hover effect and colours, plus the animation **Test**. See [Widget & minimap button](#widget--minimap-button).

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
| `/ras widget [on\|off\|default\|guild]` | Open/close the Widget window, enable/disable the widget, or pick its logo set |
| `/ras minimap [dark\|light\|default\|guild]` | Show/hide the minimap button, or pick its guild style / the shared logo set |

`/raidassign` and `/raidassignments` accept the same subcommands as `/ras`. Outside a raid, `/ras channel`, `ms`, `sync` and `restore` only print a notice; `/ras widget` and `/ras minimap` work outside a raid.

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

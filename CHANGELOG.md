# Changelog

All notable changes to RaidAssignments (WotLK 3.3.5a).

## v0.2.0 - Test mode
- Click **Test mode: OFF/ON** in the addon window, or type `/ras test`.
- Loads a built-in 25-player mock roster with varied classes, even when solo.
- Assignment dropdowns use the mock names while test mode is enabled.
- **Announce assignments** prints the report to your local chat frame instead of sending it, so test reports cannot accidentally reach the raid.
- Test mode is always OFF after logging in. Turn it off to restore the live group roster and normal chat announcements.

## v0.2.1 - Slash command fix
Use `/raidassignments` or `/raidassign` to open/close the window. `/ras` remains as a short alias, but another addon may already claim that short command. Use `/raidassignments test` or `/raidassign test` to toggle test mode.

## v0.2.2 - 3.3.5a border compatibility fix
Replaced the unavailable `DialogBorderTemplate` inheritance with four simple border textures supported by the 3.3.5a UI API.

## v0.2.3 - Packaging correction
Removed the remaining `DialogBorderTemplate` reference from the actual Lua source.

## v0.2.4 - Fixes
- Give each dropdown a unique global frame name, required by the WotLK 3.3.5a UIDropDownMenu template.
- Reparent retired row frames/font strings to UIParent instead of nil during roster/tab rebuilds.

## v0.2.5 - Tab template fix
- Give ICC, LK, and RS tab buttons unique global names. The WotLK 3.3.5a `CharacterFrameTabButtonTemplate` requires named buttons for its `OnShow` handler.

## v0.2.6 - Tab organization
- Removed the separate Lich King tab. All Lich King assignments now appear as clearly labeled sections under the ICC tab.
- The addon automatically maps a previously saved active tab of `LK` to `ICC`.

## v0.2.7 - Class-colored dropdowns
- Player names in assignment and target dropdown menus now use their WoW class colors.
- Players without a recognized class color fall back to white.

## v0.2.8 - Announcement preview fix
- Removed the unsupported `EditBox:GetStringHeight()` call.
- Size the preview scroll child using the generated announcement line count.
- Corrected the preview line separator to use actual newline characters.

## v0.2.9
- Fixed the announcement preview scroll frame failing in WoW 3.3.5a by assigning the `UIPanelScrollFrameTemplate` frame a global name.

## v0.3.0
- Fixed live announcements failing with `SendChatMessage(): Invalid escape code` by replacing the literal pipe separator with a plain-text hyphen separator.

## v0.3.1
- Cleaned up chat reports: sends one compact message per assignment section, groups unassigned slots together, and splits long sections only between assignments.

## v0.3.2
- Updated announcement reports to omit unassigned slots and skip sections with no assigned raiders.

## v0.3.3
- Formatted announcement reports to output a `[RaidAssignments]` header followed by one line per assigned item and `Raging Spirits Wave 1` / `Raging Spirits Wave 2` lines (`Misdirection` + `Tricks of the Trade`).

## v0.3.4
- Filtered spell/role assignment dropdowns to only display raiders whose class can perform the spell or role, while keeping Target dropdowns open to the full roster.

## v0.3.5
- Filtered the Target dropdowns for Misdirection 1 & 2 and Tricks of the Trade 1 & 2 to only display tank classes (Warrior, Paladin, Death Knight, Druid).

## v0.3.6
- Added a `Roster` tab with 3 tank selection dropdowns: `/mt` (`MAINTANK`) with override support, `/ma` (`MAINASSIST`) with override support, and a tank-capable classes dropdown (`Warrior`, `Paladin`, `Death Knight`, `Druid`).

## v0.3.7
- Sorted dropdown roster entries first by class, then alphabetically by player name.
- Renamed Ruby Sanctum tank and dispeller slots and added a Paladin `Judgement of Light` assignment.
- Replaced individual Misdirection/Tricks rows under Raging Spirits with `Raging Spirits (1,3)` and `Raging Spirits (2,4)` Rogue/Hunter pair dropdowns formatted as `Raging Spirits (1,3): <raider1name>, <raider2name>` and `Raging Spirits (2,4): <raider3name>, <raider4name>`.

## v0.3.8
- Roster tab: Main Tank, Main Assist, and Third Tank dropdowns now list only tank-capable classes (Warrior, Paladin, Death Knight, Druid).
- Renamed "Tank Class" to **Third Tank** and made it a player dropdown. For Ruby Sanctum: Main Tank = outside tank, Main Assist = outside adds tank, Third Tank = inside tank.
- Ruby Sanctum tab no longer has its own tank dropdowns; it shows the Roster tab tanks read-only and includes them in its announcement.
- Condensed layout: shorter rows, tighter section spacing, smaller window.
- Fixed live-roster class detection (now uses the English class token from `GetRaidRosterInfo`), so class filters and class colors work in a real raid.

## v0.3.9
- Dynamic ICC slots: the number of slots follows how many raiders of the matching class are in the raid, up to a cap. Innervate (Druids, uncapped), Aura Mastery (Paladins, max 4), Divine Sacrifice (Paladins, max 3), Hymn of Hope (Priests, max 3), Holy Wrath (Paladins, max 4). Sections with no eligible class are hidden. Saved picks in hidden slots are kept.
- Announcements skip assigned players who are no longer in the roster.
- Roster tab: tooltip on **Clear this tab** explains it does not reset tanks assigned via `/mt` and `/ma`.

## v0.3.10
- **Announce assignments** now only opens the preview window in test mode. Outside test mode it posts to chat, and in a raid only if you are raid leader or assistant; otherwise it prints a local notice and sends nothing. Solo or empty tabs also print a local notice instead of erroring.

## v0.3.11
- Announcements now post to `/raid` chat instead of raid warning (still limited to raid leader/assistant).

## v0.3.12
- Test mode now pre-fills a sample set of assignments and tanks with fake names (some slots left empty) each time it is turned on.
- Test mode uses its own storage, so fake picks never overwrite or mix with your real saved assignments and tanks; turning test mode off restores your real ones.

## v0.3.13
- Fixed `attempt to call global 'UnitIsRaidLeader' (a nil value)` when announcing: that function does not exist in 3.3.5a. Leader/assistant status is now read from the raid roster rank.
- Announce now checks for assignments first and prints "Nothing has been assigned on this tab" to chat when there is nothing to send (also in test mode, instead of opening an empty preview).

## v0.4.0
- Hand of Salvation slots are now dynamic: one per Paladin in the raid (max 2); hidden when there are none.
- Test mode now fills every field (all dynamic slots, targets and tanks) from the mock roster.
- Removed the announcement preview window. In test mode the report prints to your local chat frame.
- All dropdowns are sized to fit the longest possible character name (12 characters).
- Test mode is switched off every time you log in; leftover test data is discarded.
- ICC tab now shows Main Tank and Main Assist (from the Roster tab) read-only, and includes them in the announcement.

## v0.5.0
- Tab order is now Roster, ICC, RS, Pug Tools.
- Section headings for ICC groups are always shown. When no raider of the needed class is in the raid, the heading shows "No eligible raiders in the raid."
- Ruby Sanctum: "Judgement of Light" renamed to "Inside Judgement of Light".
- Roster tab: new Healers section with 6 dropdowns (Priest, Paladin, Druid, Shaman). Not used for anything yet. Test mode fills them.
- New Pug Tools tab: **Edit Loot Rules** text box with a **Post Loot Rules** button (local chat in test mode, otherwise raid chat, leader/assistant only), and a mock **Main Spec Changes** button.

## v0.5.1
- Ruby Sanctum: renamed the inside dispel slots to "1st Dispel/Hand of Freedom" and "2nd Dispel/Hand of Freedom" (announcements use the new names; saved picks are kept).
- ICC: Hand of Salvation now allows up to 5 slots (one per Paladin in the raid).
- Roster tab announcement now reads "Main Tank: <name>" and "Main Assist: <name>" without the /mt and /ma commands.

## v0.6.0
- **Debug logging:** new **Debug: ON/OFF** button (header) or `/ras debug [on|off|echo]`. While on, the addon records tab changes, dropdown selections, roster/group changes, test mode toggles, announcement attempts and every line sent. Errors (for example a failed `SendChatMessage`) are always recorded. The log keeps the last 300 lines, is saved between sessions, and opens in a scrollable, copyable window via the **Log** button or `/ras log` (`/ras log clear` empties it). `/ras debug echo` also prints each line to the chat frame.
- **Announcement channel:** new **Send to: /raid | /rw** button (also `/ras channel raid|rw`). `/rw` posts as a raid warning. In a raid, posting requires raid leader or assistant; otherwise (or when solo) the report is printed to your local chat frame. Parties always use `/party`. The choice is saved. The same rule applies to **Post Loot Rules**.

## v0.6.1
- Spam protection (part 1): **Announce assignments** and **Post Loot Rules** share a 5 second cooldown. The buttons are disabled and show "Wait Ns" while it runs.
- The **Announce assignments** tooltip shows how many lines will be sent and a red warning when that is more than 10.

## v0.6.2
- The short slash command is now `/ras` (was `/ra`). `/raidassignments` and `/raidassign` are unchanged.

## v0.6.3
- Removed the bottom-right Close button (use the X in the top corner).
- Moved the **Test mode** and **Debug** buttons to the bottom row, next to **Log**. The window is slightly wider (740) to fit them.

## v0.6.4
- New **General** tab (after Roster) holding the general raid assignments: Innervate, Aura Mastery and Divine Sacrifice. They moved off the ICC tab; saved picks are kept. The ICC tab now has the Main Tank/Main Assist summary and the Lich King sections.

## v0.7.0
- The window title now shows the addon version (read from the `.toc`), for example `RaidAssignments v0.7.0`.
- Added a "Made for <SoulShatter> on Warmane: Icecrown." footer at the bottom of the window.
- The **Announce assignments** tooltip now previews the lines that will be sent to chat (the first 15, then "... and N more"), alongside the line count and spam warning.
- Tabs at the top now sit flush against each other instead of having gaps between them.
- Narrowed the window from 740 to 690 to remove dead space on the right; the bottom-row buttons are slightly narrower to fit.

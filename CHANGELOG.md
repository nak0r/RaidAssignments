# Changelog

All notable changes to RaidAssignments (WotLK 3.3.5a).

## v0.9.0
- **Tooltip background texture fixed**
- **Pug Tools - MS change recorder:** The mock **Main Spec Changes** button is replaced by **Request MS Changes** with an adjustable **Timer (sec)** box (10-600, default 60, saved). Pressing it announces `Post MS Changes in raid chat now!` (to the chosen **Send to** channel), opens the **Main Spec Changes** window and listens to `/raid` for the timer length.
- **Detection:** A raid message containing a standalone `MS` (any case) is recorded as that player's main spec change; the text after it is the spec (`MS Frost`, `ms: Holy`, `my ms is now Resto`). A player's latest message wins. Item links are stripped and specs are capped at 40 characters. The addon's own announcements are ignored.
- **MS window:** Shows the countdown and one row per detected raider (class-colored name on the left, detected spec on the right), updating live. **Open MS Window** on Pug Tools (or `/ras ms`) reopens it.
- **After the countdown:** `MS changes are closed.` is announced and the spec boxes become editable for the raid leader/assistant. **Accept Changes** finalizes the list; editing any entry requires clicking it again.
- **Reporting:** Accepted changes are included in **Announce assignments** on Pug Tools (new **Main Spec Changes** checkbox), as `Main Spec Changes: Name: Spec / Name: Spec` split across lines at about 240 characters. Unaccepted changes and players who left are not reported. **Clear this tab** (Pug Tools) and **Clear all tabs** reset them.
- **Repeat requests:** Starting another request keeps the existing entries; new messages only add to or edit them. Any added, changed, edited or cleared entry requires **Accept Changes** again (unchanged entries keep the list accepted).
- **When MS changes are cleared:** Only when you join or leave a group, or with **Clear this tab** (Pug Tools), **Clear all tabs** or the per-row **X** button. Starting another request, closing the window or relogging never clears them. (Joining/leaving also cancels a running countdown; toggling test mode drops the mock session data without touching your saved accepted list.)
- **Clear single entries:** Each row in the MS window has an **X** button that removes that raider's entry (after the countdown, leader/assistant only; requires accepting again).
- **Test mode:** Starting a request simulates raid chat from mock players so the whole flow can be tried solo (nothing is sent to the raid).
- **Main Spec Changes Window Layout (`MainSpec.lua`):** Increased `RaidAssignmentsMSFrame` height from `440` to `472` and adjusted the scroll frame bottom anchor from `60` to `88` so the **Add Raider** controls sit cleanly above the bottom action buttons.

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

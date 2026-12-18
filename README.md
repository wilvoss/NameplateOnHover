# Nameplates on Hover (NOH)

A World of Warcraft: Forever add-on: hover over a unit and a small nameplate for it (name, level, health and cast bar) appears next to your cursor.

It draws its own plate instead of revealing the game's. The game only makes nameplates for up to 40 units within about 60 yards, and add-ons can't choose which, so in busy places the unit you hover often has no nameplate at all. This plate works for any unit you can hover, however crowded it is. Whether it works doesn't depend on any other add-on or on the game's nameplate settings; those only decide how it looks.

## Look

- **With ForeverUI's Nameplates module on**, the plate is drawn by ForeverUI's own nameplate code, so it looks exactly like your ForeverUI plates and follows their settings. ForeverUI's rules about which units get plates don't apply to it: you asked for it by hovering.
- **Otherwise** it uses a Blizzard-style plate that follows the game's nameplate settings: size, class colours for friendly and enemy players, and names only for friendly players.
- In either style, when health bars are in class colours, players of the other faction get their name coloured by threat, red when they're PvP and yellow otherwise, so you can still tell them apart.
- If ForeverUI's drawing ever fails (for example after a ForeverUI update), the Blizzard style is used instead.
- **If ForeverUI shows tooltips at the cursor**, the tooltip for units in the world is hidden while Nameplates on Hover is on, so it doesn't cover the plate. Tooltips for unit frames, items and spells are unchanged.

## The 40-nameplate cap

The game draws nameplates for at most 40 units, and add-ons can't choose which. With **Always Show Nameplates** on, those 40 fill up quickly in a busy place. The unit you want often isn't one of them. You can even click a unit to target it, move the mouse away, and find it still has no nameplate.

With **Always Show Nameplates** off (Options → Nameplates), the game only draws the nameplates you ask for, such as your target's, so it never reaches the cap. Click a unit and its nameplate always appears. Nameplates on Hover covers everything else: hover over any unit to see its plate without targeting it.

Either setting works with the add-on; which you use is up to you.

## Install

Copy the `NameplatesOnHover` folder into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

## Usage

- `/noh` opens the settings. You can also find them under **Options → AddOns → Nameplates on Hover (NOH)**.
- **Pop Out** (top right of the settings) moves the settings into their own window that you can move and resize. **Dock** in that window puts them back. While popped out, `/noh` and the minimap button open the window, and the Options page has a button that opens it.
- **On / off**: right-click the minimap button, `/noh toggle` (or `/noh on`, `/noh off`), or a key you set under **Options → Keybindings → AddOns**.
- **Minimap button**: left-click opens the settings, right-click turns the add-on on or off, and dragging moves it round the map. It reads "NOH" in gold, grey while the add-on is off. The **Minimap Button** checkbox on the settings page (or `/noh minimap`) hides or shows it.
- `/noh debug` prints what the add-on sees for the unit under your mouse.
- `/noh reset` puts every setting back to its default and reloads the UI.

## Settings

- **Modifier Keys**: Shift, Ctl and Alt checkboxes, all off by default. The plate only shows while every ticked key is held.
- **Reveal For**: the unit types that get the plate.
  - Friendly Players
  - Friendly Pets & Minions
  - Friendly NPCs
  - Neutral NPCs
  - Enemy Players
  - Enemy Pets & Minions
  - Enemy NPCs
- **Groups: Friends / Guild Members / Group Members / Raid Subgroup**: people in a ticked group get the plate even if their unit type is unticked above. Friends means your friends list and Battle.net friends. Group Members means everyone in your party or raid. Raid Subgroup means only your own group of five in a raid, for healers looking after their group. Ticking Group Members unticks Raid Subgroup and the other way round, since it already includes them; the unticked one is crossed out. All but Raid Subgroup are on by default.
  - **Always Show**, a checkbox at the right of the title, applies to every ticked group. Off (the default): hovering a member shows every nearby member's nameplate. On: nearby members always have theirs. Either way, NOH switches the game's Always Show Nameplates on while someone in a ticked group is online, outside dungeons and raids, and shows other units' names in place of their nameplates. NOH puts the setting back when it stops, and on logout.
  - **Sparkles**: a ticked group has a little cluster of stars at the far right of its row. Click it to turn that group's sparkles on or off (Friends on by default, the others off). While on, the stars and the group's checkbox are in its colour (Friends magenta, Guild Members green, Group Members cyan, Raid Subgroup the raid orange), and sparkles in that colour circle the plate of any member NOH shows you: the plate at your cursor, your target's nameplate, and their nameplates when Groups reveals them. Someone in several groups gets all their colours in the one ring of sparkles, shared out equally.
- **Ignored: Raids / Dungeons / Towns / Combat** (all off by default): no plate in a ticked place. Towns means anywhere the game counts as resting (cities and inns).
- **Override Behavior: People Win / Places Win** (People Win by default): decides what happens when someone ticked under Groups is hovered in a place ticked under Ignored. People Win: they still get the plate there. Places Win: no plate. It's greyed out until both boxes have a tick.
- **Glow**: how the group sparkles look. Each style's preview has its own **Speed** slider, 1 (slow) to 5 (fast), 3 by default, and **Intensity** slider, 1 (faint) to 5 (full brightness), 5 by default. **Style** shows each look (Stars, Dots, Ping, Collapse or Fire, Dots by default; Ping sends outlines of the plate rippling outwards like sonar, Collapse sends them closing in on the plate, Fire spins six fireballs in the groups' colours round the plate like a fire enchant on a blade, and Flames hangs a small upside-down fire under the plate) running round a sample nameplate; click one to choose it. The chosen one has a gold border.

## Group line

A line under the plate names the groups the unit is in, such as `Friend, Guild` (from Friend, Guild, Group, Subgroup; only the ones that apply, and Subgroup only in a raid, where it replaces Group for your own five). Players from the other faction get their faction's name (`Alliance` or `Horde`), red when they're PvP and yellow otherwise, like their name. It has no brackets and its own colour, so it isn't mistaken for a pet's owner or an NPC title.

## Notes

- **No second plate.** A unit that already has a nameplate on screen (the game's or ForeverUI's) doesn't get one on hover. This follows whatever decides those plates: the game's nameplate options, and ForeverUI's rules such as Only show my target. A plate that's nearly invisible (behind a wall) or only a name doesn't count, so those units still get the hover plate.
- The plate shows for units in the 3D world, not when your mouse is on a unit frame or raid frame.
- On Forever some unit details are hidden from add-ons. The plate still fills its health bar; the percentage or cast bar may be blank when the game won't share them.
- The `## Interface` value in the `.toc` is `16001` (Forever 1.60.1). Update it when the game version changes.

## License

Copyright Wil Voss. Released under the [PolyForm Noncommercial License 1.0.0](LICENSE.md): you may use, change and share it for any noncommercial purpose.

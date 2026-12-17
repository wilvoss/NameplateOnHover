# Nameplate on Hover

A World of Warcraft: Forever add-on: hover over a unit and a small nameplate for it (name, level, health and cast bar) appears next to your cursor.

It draws its own plate instead of revealing the game's. The game only makes nameplates for up to 40 units within about 60 yards, and add-ons can't choose which, so in busy places the unit you hover often has no nameplate at all. This plate works for any unit you can hover, however crowded it is. Whether it works doesn't depend on any other add-on or on the game's nameplate settings; those only decide how it looks.

## Look

- **With ForeverUI's Nameplates module on**, the plate is drawn by ForeverUI's own nameplate code, so it looks exactly like your ForeverUI plates and follows their settings. ForeverUI's rules about which units get plates don't apply to it: you asked for it by hovering.
- **Otherwise** it uses a Blizzard-style plate that follows the game's nameplate settings: size, class colours for friendly and enemy players, and names only for friendly players.
- If ForeverUI's drawing ever fails (for example after a ForeverUI update), the Blizzard style is used instead.

## Install

Copy the `NameplateOnHover` folder into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

## Usage

- `/noh` opens the settings. You can also find them under **Options → AddOns → Nameplate on Hover**.
- **On / off**: the checkbox at the top of the settings, `/noh toggle` (or `/noh on`, `/noh off`), or a key you set under **Options → Keybindings → AddOns**.
- `/noh debug` prints what the add-on sees for the unit under your mouse.

## Settings

- **Require these modifier keys**: Shift, Control and Alt checkboxes, all off by default. The plate only shows while every ticked key is held.
- **Always Reveal For: Friends / Party members / Guild members / Raid members** (all off by default): people in a ticked group get the plate even if their unit type is unticked below. Friends means your friends list and Battle.net friends.
- **Always Ignore In: Raids / Dungeons / Towns / Combat** (all off by default): no plate in a ticked place. Towns means anywhere the game counts as resting (cities and inns).
- **When both apply: Places win / People win** (Places win by default): decides what happens when someone ticked under Always Reveal For is hovered in a place ticked under Always Ignore In. Places win: no plate. People win: they still get the plate there. It's greyed out until both columns have a tick.
- **Show the Nameplate on Hover For**: the unit types that get the plate.
  - Friendly Players
  - Friendly Pets & Minions
  - Friendly NPCs
  - Neutral NPCs
  - Enemy Players
  - Enemy Pets & Minions
  - Enemy NPCs

## Group line

A line under the plate names the groups the unit is in, such as `Friend, Guild` (from Friend, Party, Guild, Raid; only the ones that apply). Players from the other faction get their faction's name (`Alliance` or `Horde`) in red, whether or not you can attack them. It has no brackets and its own colour, so it isn't mistaken for a pet's owner or an NPC title.

## Notes

- The plate shows for units in the 3D world, not when your mouse is on a unit frame or raid frame.
- On Forever some unit details are hidden from add-ons. The plate still fills its health bar; the percentage or cast bar may be blank when the game won't share them.
- The `## Interface` value in the `.toc` is `16001` (Forever 1.60.1). Update it when the game version changes.

## License

Copyright Wil Voss. Released under the [PolyForm Noncommercial License 1.0.0](LICENSE.md): you may use, change and share it for any noncommercial purpose.

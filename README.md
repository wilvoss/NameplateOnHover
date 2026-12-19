# Nameplates on Hover (NOH)

A World of Warcraft: Forever add-on that hides nameplates until you want them: hover over a unit and its nameplate appears at your cursor.

**Alpha.** This is an early test version (0.9.0-alpha). Much of it hasn't been tested widely in game yet, so expect rough edges, and please report anything that looks wrong.

The nameplate of the unit you hover over follows your cursor. If the unit is already showing one above its head, as your target does, that one stays where it is instead. If you hover over someone in one of your groups, the nameplates of the other members nearby appear above their heads.

The add-on draws the nameplate at your cursor itself. All the others are the game's own (or ForeverUI's), so for those it needs the game's **Always Show Nameplates** on, and the game's nameplates on for the unit types you've ticked. It turns those on by itself, remembers how they were, and keeps the nameplates hidden until they're wanted. If you turn one of those settings off afterwards, it stays off. As usual in the game, a unit whose nameplate is on has no name over its head, and that includes the hidden ones.

## Look

- **With ForeverUI's Nameplates module on**, you see ForeverUI's nameplates. Its rules about which units get one (such as Hide pets) don't apply to the ones you hover over or select: you asked for them.
- **Otherwise** you see the game's own nameplates, and the one at your cursor looks the same, following the game's nameplate settings.
- **If ForeverUI shows tooltips at the cursor**, the tooltip for units in the world is hidden while Nameplates on Hover is on, so it doesn't get in the way. Tooltips for unit frames, items and spells are unchanged.

## The 40-nameplate cap

The game draws nameplates for at most 40 units, and add-ons can't choose which. With **Always Show Nameplates** on, those 40 fill up quickly in a busy place. The unit you want often isn't one of them. You can even click a unit to target it, move the mouse away, and find it still has no nameplate.

Nameplates the add-on is hiding count towards the 40 too. The nameplate at your cursor doesn't depend on any of this: the add-on can show it for any unit you hover over. But in a crowd, some members of a group may not get theirs.

## Install

Copy the `NameplatesOnHover` folder into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

## Usage

- `/noh` opens the settings. You can also find them under **Options → AddOns → Nameplates on Hover**.
- **Pop Out** (top right of the settings) moves the settings into their own window that you can move and resize. **Dock** in that window puts them back. While popped out, `/noh` and the minimap button open the window, and the Options page has a button that opens it.
- **On / off**: right-click the minimap button, `/noh toggle` (or `/noh on`, `/noh off`), or a key you set under **Options → Keybindings → AddOns**.
- **Minimap button**: left-click opens the settings, right-click turns the add-on on or off, and dragging moves it round the map. It reads "NOH" in gold, grey while the add-on is off. A small warning icon on it means a game setting is stopping Group Focus from working; hover over the button to see which one. The **Minimap Button** checkbox on the settings page (or `/noh minimap`) hides or shows it.
- `/noh debug` prints what the add-on sees for the unit under your mouse.
- `/noh reset` puts every setting back to its default, puts back the game settings it had turned on, and reloads the UI.

## Settings

- **Modifier Keys**: Shift, Control and Alt checkboxes, all off by default. Nameplates only show on hover while every ticked key is held.
- **Reveal For** (all on by default): the unit types whose nameplates stay hidden until you hover over or select the unit, even ones you already had on. The add-on doesn't hide unticked types: the game (or ForeverUI) decides which of those show, and hovering over one with no nameplate still shows it at your cursor. The exception: if you've turned that type's nameplates off in the game and its name shows over its head instead, hovering shows nothing. Ticking a type turns its nameplates on in the game, and turning them off in the game unticks it here. The **crossed swords** at the right of each type say whether the add-on works in combat for it. On, its nameplates stay hidden until hovered. Off (with a red NO symbol), they show while the unit is fighting. It's on by default for the friendly types and off for the rest.
  - Friendly Players
  - Friendly Pets & Minions
  - Friendly NPCs
  - Neutral NPCs
  - Enemy Players
  - Enemy Pets & Minions
  - Enemy NPCs
- **Group Focus: Friends / Guild Members / Party Members** (all on by default): hovering over someone in a ticked group shows their nameplate at your cursor and those of the group's other nearby members above their heads, even if their unit type is unticked above. Friends means your friends list and Battle.net friends. Party Members means the people in your party; in a raid, the others in your own group of five (never the whole raid).
  - **Glow**: a ticked group has a little cluster of stars at the far right of its row. Click it to turn that group's glow on or off (all on by default). While on, the stars are in its colour (Friends magenta, Guild Members green, Party Members blue), and a member's nameplate glows in that colour whenever it's on screen, whoever put it there. Nameplates of friendly players in dungeons and raids can't glow: the game locks them away from add-ons. Someone in several groups gets all their colours in the one glow, shared out equally.
  - **Full opacity on hover**: any nameplate you hover over is at full opacity, even if the game or ForeverUI fades it.
  - **Always On and Hide Others** (off by default): nearby members of your ticked groups always show their nameplates, and other friendly players and their pets show nothing until you hover over them. NPCs, enemies and your target aren't affected. Turning it on also turns on the game's Always Show Nameplates and Friendly Player Nameplates. Turning it off leaves those on, and group members go back to showing on hover. It can't hide or show friendly players in dungeons and raids, where the game locks their nameplates, so those stay above their heads when you hover too.
  - **Fix Now**: Group Focus needs the game's Always Show Nameplates and Friendly Player Nameplates. If you turn one off, a chat message, the settings page and the minimap button say so, and this button at the top of the settings page turns it back on.
- **Ignored: Raids / Dungeons / Cities** (all off by default): in a ticked place the add-on steps aside. Nothing shows on hover or through **Always On and Hide Others**, and your own nameplate settings, as they were before the add-on changed them, come back until you leave. If you're in combat, that waits until it ends. Nameplates on screen keep their glow. Raids and Dungeons are there because the game won't let the add-on hide friendly nameplates in them. Cities is for when the crowds make hovering unreliable (see the 40-nameplate cap above). It means the major ones: Stormwind, Ironforge, Darnassus, Orgrimmar, Thunder Bluff and Undercity.
- **Group Focus Glow**: how the group glow looks. Each style's preview has its own **Speed** slider, 1 (slow) to 5 (fast), 3 by default, and **Intensity** slider, 1 to 5: for most styles how bright the glow is (5, full brightness, by default), but for Ping and Collapse the line's thickness and spacing, for Orbs their size, for Emit how far it spreads and how high it rises (and, below 3, how bright), and for Sparkles how many there are (3, the style as designed, by default). **Style** shows each look (Stars, Dots, Ping, Collapse, Orbs, Emit, Rider or Sparkles, Dots by default; Ping sends outlines of the plate rippling outwards like sonar, Collapse sends them closing in on the plate, Orbs spins six glowing orbs in the groups' colours round the plate, Emit sends glowing embers up from the health bar, Rider sweeps a light side to side just above the plate, and Sparkles pops little magic-wand stars in and out round it) running round a sample nameplate; click one to choose it. The chosen one has a blue border. Click the star at the top right of a style to make it a favourite: favourites show small in a Favorites row above the styles, where clicking one chooses it and its star removes it. Each group glows in its own colour (Friends magenta, Guild green, Party blue); with the game's colour-blind settings on (Accessibility: Colorblind Mode), the glows switch to the item-quality colours you can adjust there: Guild in the Uncommon colour, Friends in Epic, Party in Rare.

## Notes

- **No second nameplate.** If a unit is already showing one above its head, it stays there when you hover over the unit, and only comes to full opacity.
- **Nameplates appear from farther away** while the add-on is on, except in major cities, dungeons and raids, where the game's default distance is used. If ForeverUI draws your nameplates, its own View distance applies instead.
- **Turning the add-on off** puts back the game settings it had changed. Turning it on again turns them back on.
- **In combat** the add-on's settings are locked, because the game doesn't allow nameplate settings to change then. The pop-out window closes.
- Hovering works for units in the 3D world, not when your mouse is on a unit frame or raid frame.
- The `## Interface` value in the `.toc` is `16001` (Forever 1.60.1). Update it when the game version changes.

## License

Copyright Wil Voss. Released under the [PolyForm Noncommercial License 1.0.0](LICENSE.md): you may use, change and share it for any noncommercial purpose.

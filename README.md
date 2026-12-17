# Nameplate on Hover

A World of Warcraft: Forever add-on that hides nameplates for the unit types you choose and shows them only while you hover over the unit (or while it is your target).

## Unit types

You can turn hover-only mode on or off for each of these:

- Yourself (Personal Resource Display)
- Friendly Players
- Friendly Pets & Minions
- Friendly NPCs
- Neutral NPCs
- Enemy Players
- Enemy Pets & Minions
- Enemy NPCs

Unit types you leave unchecked keep Blizzard's normal nameplate behaviour.

## Install

Copy the `NameplateOnHover` folder into:

```
World of Warcraft\_forever_\Interface\AddOns\
```

## Usage

- `/noh` (or `/nameplateonhover`) opens the settings panel. You can also find it under **Options → AddOns → Nameplate on Hover**.
- **Required modifier key**: None, Shift, Control or Alt. When set, hovering only reveals a plate while that key is held.
- **Always show current target**: keeps your target's plate visible when you are not hovering over it.
- **Turn on Blizzard nameplates as needed**: a plate can only appear on hover if Blizzard nameplates are enabled for that unit type. With this checked, the add-on turns the matching nameplate settings on, out of combat. It never turns them off.

## Notes

- Hidden plates are made fully transparent, not removed, so they can still be clicked to target the unit.
- Friendly nameplates inside dungeons and raids are protected by Blizzard, and add-ons cannot change them there.
- The `## Interface` value in the `.toc` is `16001` (Forever 1.60.1). Update it when the game version changes.

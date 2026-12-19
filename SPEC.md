# Nameplates on Hover: what it should do

This spec describes what the add-on does and the rules it follows. Where anything else disagrees with it, the spec is right.

## 1. Purpose and core rules

NOH lets players see nameplates on hover for units that aren't currently showing one, with control over which units it covers. Modifier keys can limit when hovering works. Three features control the rest:

- **Reveal For**: which unit types get a nameplate on hover (section 2).
- **Group Focus**: hovering one member of a group shows the nameplates of every nearby member (section 4). Its option **Always On and Hide Others** keeps those nameplates on (section 5), and its glows highlight them (section 6). Group Focus overrides Reveal For.
- **Ignored**: zones where NOH shows no nameplates on hover or through Always On and Hide Others (section 7). Ignored overrides both Reveal For and Group Focus.

Core rules:

- 1.1 A unit that is already showing a nameplate never gets a second one. If the one it has is faded, hovering brings it to full opacity (2.6); otherwise hovering does nothing for that unit.
- 1.2 NOH draws what the game draws for a nameplate, in the game's fixed position above the unit. There is one exception: when a glow would overlap information on the nameplate, that content is shifted just enough to avoid the overlap.
- 1.3 NOH works alongside ForeverUI and respects how it manages and draws nameplates.
- 1.4 On the game's Options > Nameplates page, NOH concerns itself only with **Friendly Player Nameplates**, its sub-settings, **Always Show Nameplates**, and the settings that turn nameplates on or off for the unit types in Reveal For. Every other setting there is left to whatever is drawing the nameplates, the game or ForeverUI, along with its results.
- 1.5 NOH changes a game setting only when the player clicks something in NOH that says it will.
- 1.6 NOH respects the player's choices. The game's settings, and ForeverUI's when its nameplates are on, decide what a nameplate looks like and which ones show without hovering. **Always On and Hide Others** is the one exception, and only as section 5 describes. Nameplates that are on in the game only because NOH turned them on stay hidden until hovered (2.10), so the player still sees what they chose.
- 1.7 Everything works the same with and without ForeverUI.

Words used below:

- **Hover nameplate**: a nameplate that shows because of NOH, above the unit.
- **Member**: a player in at least one ticked group.
- **Outsider**: a friendly player who isn't a member, or a friendly player's pet or minion.
- **Nearby**: close enough for the game to draw a nameplate.

## 2. Hovering and Reveal For

- 2.1 Hovering a unit shows its nameplate when all of these are true:
  - NOH is on, and the player isn't in an Ignored zone.
  - The mouse is on a unit in the world, not on a unit frame or raid frame.
  - Every ticked modifier key is held.
  - The unit's type is ticked under Reveal For, or the unit is a member.
  - The unit isn't already showing a nameplate.
- 2.2 The unit types are Friendly Players, Friendly Pets & Minions, Friendly NPCs, Neutral NPCs, Enemy Players, Enemy Pets & Minions and Enemy NPCs, all ticked by default.
- 2.3 The modifier keys are Shift, Control and Alt, none ticked by default.
- 2.4 A names-only nameplate, or one faint behind a wall, counts as already showing. One that NOH is hiding doesn't.
- 2.5 The hover nameplate disappears when the mouse leaves the unit.
- 2.6 A nameplate shown because of hovering is at 100% opacity, even if distance or a setting would fade it. The same goes for a faded nameplate that is already showing: it is at 100% while its unit is hovered, and fades again when the mouse leaves.
- 2.7 Your own character never gets one.
- 2.8 If the game has no nameplate for the unit, nothing shows. If it has one that is hidden, hovering shows it.
- 2.9 Hovering needs the game's Always Show Nameplates on, and the game's nameplates on for each ticked unit type. While any of these is off, NOH says so on the settings page and the minimap button, and offers a Fix Conflicts button that turns on what's missing.
- 2.10 NOH hides the nameplates that Fix Conflicts, or ticking Always On and Hide Others, brought out until they are hovered. Nameplates the player already had on keep showing as normal, and so do your target's and those of enemies that are fighting.

## 3. How the hover nameplate looks

- 3.1 With ForeverUI's nameplates on, it looks like a ForeverUI nameplate and follows ForeverUI's look settings. ForeverUI's rules about which units get nameplates don't apply to it.
- 3.2 Otherwise it looks like the game's own nameplate, with name, level, health bar and cast bar, following the game's size, class colour and Only Show Names settings.
- 3.3 When a glow would overlap information on the nameplate, that content is shifted to clear it (1.2).
- 3.4 If ForeverUI shows tooltips at the cursor, its tooltips for units in the world are hidden while NOH is on.

## 4. Group Focus

- 4.1 There are three groups, all ticked by default:
  - Friends: your friends list and Battle.net friends.
  - Guild Members.
  - Party Members: your party, or in a raid the others in your own group of five.
- 4.2 Hovering a member of a ticked group shows the hover nameplate of every nearby member of that group, not just the one under the mouse. They all disappear when the mouse leaves.
- 4.3 Hovering someone in several ticked groups shows the members of all of those groups.
- 4.4 If the member under the mouse is already showing a nameplate, 1.1 applies to them, and the rest of their group still appears.
- 4.5 Modifier keys apply to this as they do to any hover.
- 4.6 Group Focus overrides Reveal For: members of ticked groups get hover nameplates even if Friendly Players is unticked there.

## 5. Always On and Hide Others

An option of Group Focus, off by default. It can't be ticked while no group is ticked. Unticking the last group unticks it too.

### 5a. While it's on

- 5.1 Every nearby member of a ticked group has their nameplate showing all the time. It is the same nameplate hovering would show. No hovering or modifier key is needed. Ignored zones are the exception (7.2).
- 5.2 That nameplate is drawn as the game's settings say: a full nameplate with Only Show Names off, just the name with it on. Changing the setting takes effect straight away.
- 5.3 The nameplates of outsiders are hidden. Hovering an outsider shows theirs, as in section 2.
- 5.4 Your target, NPCs and enemies aren't affected.
- 5.5 A hidden outsider keeps the name over their head if the game is set to show friendly players' names, and has nothing if it isn't.
- 5.6 Someone who becomes a member (joins your party, say) gets their nameplate within moments. Someone who stops being one is hidden just as quickly.

### 5b. The game settings

- 5.7 It needs the game's Always Show Nameplates and Friendly Player Nameplates on. Ticking it turns on whichever is off.
- 5.8 Unticking it leaves those game settings on. Members' nameplates go back to showing on hover, and the nameplates Fix Conflicts or this option brought out stay hidden until hovered (2.10). Friendly player nameplates the player already had on show as normal again.
- 5.9 The game refuses these changes in combat, so the settings are unavailable in combat (8.7).
- 5.10 While it's on and either setting is off, NOH shows a warning on the settings page and the minimap button, and offers a Fix Conflicts button that turns on what's missing.
- 5.11 If either setting is switched off during play, a chat message says so once.

### 5c. While it's off

- 5.12 Always On and Hide Others hides no nameplates and gives no warnings of its own. Members' nameplates show on hover as in section 4.

## 6. Glow

- 6.1 Each group has its own glow switch, on by default, which works only while the group is ticked. One group can have the glow while another is shown without it.
- 6.2 A member's nameplate glows whenever it's visible, whether it shows because of NOH, the game or ForeverUI.
- 6.3 Friends glow magenta, Guild Members green, Party Members blue. Someone in several groups gets all their colours in one glow, in equal shares. With the game's Colorblind Mode on, the game's adjustable item-quality colours are used: Epic, Uncommon and Rare.
- 6.4 The glow goes round everything the nameplate is showing, or just the name when that's all there is. It follows the nameplate's size.
- 6.5 There is a set of glow designs to choose from, which grows over time. Each has its own Speed and Intensity settings. The chosen design applies to every group.
- 6.6 Each design has a live preview that uses the colours of the groups now glowing. Clicking one chooses it. Starring one adds it to a Favorites row at the top.

## 7. Ignored

- 7.1 The zones are Raids, Dungeons and Towns (anywhere you're resting), none ticked by default.
- 7.2 In a ticked zone, NOH doesn't show nameplates on hover, for single units or for groups, or as part of Always On and Hide Others. This starts the moment the player enters and ends the moment they leave.
- 7.3 The rest of NOH may keep working in a ticked zone, so that entering or leaving one never makes nameplates suddenly appear everywhere. In particular, nameplates that Always On and Hide Others was hiding stay hidden.
- 7.4 Ignored overrides both Reveal For and Group Focus.

## 8. Controls

- 8.1 NOH can be turned on or off by right-clicking the minimap button, with `/noh toggle`, `/noh on` or `/noh off`, or with a key binding.
- 8.2 While it's off, it does nothing: no hover nameplates, glows or hidden nameplates, and ForeverUI's tooltips are back.
  - Turning it off also puts back the game settings NOH had turned on, as they were. Turning it on again turns them back on. If the player changed one in the meantime, their choice stays.
  - In combat the game refuses these changes, so they wait until combat ends, and what NOH was hiding stays hidden until then.
- 8.3 Left-clicking the minimap button, or typing `/noh`, opens or closes the settings. Dragging the button moves it round the minimap.
- 8.4 `/noh reset` puts every NOH setting back to its default, and puts back the game settings NOH had turned on.
- 8.5 Every change on the settings page takes effect at once, without a reload.
- 8.6 Pop Out moves the page into its own window, which can be moved and resized. Dock puts it back. The choice is remembered.
- 8.7 NOH's settings are unavailable in combat, and become available again as soon as combat ends:
  - The pop-out window doesn't show. If it is open when combat starts, it closes, and it stays closed until the player opens it again.
  - With the settings in Options > AddOns, everything there is disabled, with a simple message explaining why.
  - With the settings popped out, the Open button in Options > AddOns is disabled, with a message explaining why.

## 9. Limits set by the game

- 9.1 The game has at most 40 nameplates at a time, hidden ones included, and add-ons can't choose who gets them.
- 9.2 In dungeons and raids, friendly players' nameplates are locked away from add-ons. Always On and Hide Others and glows can't work on them there.

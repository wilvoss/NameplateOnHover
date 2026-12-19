# Nameplates on Hover: what it should do

This spec describes what the add-on does and the rules it follows. Where anything else disagrees with it, the spec is right.

## 1. Purpose and core rules

NOH declutters the game's nameplates and makes them more useful. It hides them until they're wanted: when the player hovers over a unit, selects it, or keeps their friends' nameplates on. Modifier keys can limit when hovering works. Three features control the rest:

- **Reveal For**: which unit types NOH hides until hovered (section 2).
- **Group Focus**: hovering one member of a group shows the nameplates of every nearby member (section 4). Its option **Always On and Hide Others** keeps those nameplates on (section 5), and its glows highlight them (section 6). Group Focus overrides Reveal For.
- **Ignored**: contexts in which NOH steps aside and the player's own game settings decide what shows (section 7). Ignored overrides both Reveal For and Group Focus.

Core rules:

- 1.1 Hovering a unit that isn't showing a nameplate shows one at the cursor, which follows it (2.1). A nameplate that is already showing above a unit stays there when the unit is hovered. No unit ever shows two nameplates.
- 1.2 Every other nameplate is in the game's fixed position above its unit. NOH draws what the game draws for a nameplate. When a glow would overlap information on the nameplate, that content is shifted just enough to avoid the overlap. The whole nameplate then moves up by as much, so its lowest part stays as far above the unit, or the cursor, as before.
- 1.3 NOH works alongside ForeverUI and respects how it manages and draws nameplates.
- 1.4 On the game's Options > Nameplates page, NOH concerns itself only with **Friendly Player Nameplates**, its sub-settings, **Always Show Nameplates**, the settings that turn nameplates on or off for the unit types in Reveal For, and how far away nameplates appear (1.9). Every other setting there is left to whatever is drawing the nameplates, the game or ForeverUI, along with its results.
- 1.5 NOH turns on the game settings it needs by itself: the first time it runs, when NOH is turned on, when a Reveal For type is ticked, and when an Ignored context ends. It remembers how each one was. A setting the player turns off afterwards stays off until they turn it back on, tick the type again or click Fix Now. That includes after a reload or restart, when ForeverUI turns some of them back on by its own rules: NOH turns those off again.
- 1.6 The game's settings, and ForeverUI's when its nameplates are on, decide what a nameplate looks like. They also decide which ones show for any unit type that isn't ticked under Reveal For, except as section 5 describes.
- 1.7 Everything works the same with and without ForeverUI.
- 1.8 While the selected unit is showing a nameplate, it is drawn in front of every other nameplate above a unit and every other nameplate's glow. The nameplate at the cursor is drawn in front of them all.
- 1.9 While NOH is working, how far away nameplates appear depends on the place: the game's default distance in major cities (7.1), dungeons and raids, and the farthest everywhere else. A change of place during combat takes effect when combat ends. The player's own distance comes back when NOH is turned off and in Ignored contexts. While ForeverUI draws the nameplates, its own distance setting applies instead.

Words used below:

- **Hover nameplate**: a nameplate that shows because of hovering: at the cursor for the unit under the mouse, above the unit for everyone else.
- **Member**: a player in at least one ticked group.
- **Outsider**: a friendly player who isn't a member, or a friendly player's pet or minion.
- **Ignored context**: a ticked item under Ignored that applies right now (section 7).
- **Nearby**: close enough for the game to draw a nameplate.

## 2. Hovering and Reveal For

- 2.1 Hovering a unit shows its nameplate at the cursor when all of these are true:
  - NOH is on, and the player isn't in an Ignored context.
  - The mouse is on a unit in the world, not on a unit frame or raid frame.
  - Every ticked modifier key is held.
  - The unit isn't already showing a nameplate above it, or its name in place of one (2.15).
- 2.2 The unit types are Friendly Players, Friendly Pets & Minions, Friendly NPCs, Neutral NPCs, Enemy Players, Enemy Pets & Minions and Enemy NPCs, all ticked by default.
- 2.3 The modifier keys are Shift, Control and Alt, none ticked by default.
- 2.4 A nameplate counts as already showing if it would be there without the hover: the selected unit's, a member's with Always On and Hide Others, a fighting unit's while its type's combat icon is off, and one of an unticked type. A names-only nameplate, or one faint behind a wall, counts too. One that shows only because another member of the group was hovered doesn't.
- 2.5 The nameplate at the cursor disappears as soon as the mouse leaves the unit.
- 2.6 A nameplate shown because of hovering is at 100% opacity, even if distance or a setting would fade it. The same goes for a hovered unit whose nameplate stays above it: it is at 100% while hovered, and fades again when the mouse leaves.
- 2.7 Your own character never gets one.
- 2.8 The nameplate at the cursor doesn't depend on the game having one for the unit. It also shows on flight paths, for units too far away, and for units past the game's limit of 40.
- 2.9 The nameplates of a ticked type stay hidden, including ones the player already had on before NOH. They show only when the unit is hovered (or, for a member, when someone in their group is), when it is selected, while it is in combat if its type's combat icon is off (2.13), and through Always On and Hide Others.
- 2.10 NOH doesn't hide the nameplates of an unticked type: the game, or ForeverUI, decides which of them show. Hovering one that has none showing still shows it at the cursor, and the selected unit always shows its nameplate (3.1). Unticking a type doesn't change the game's settings. Ticking it turns that type's nameplates on in the game.
- 2.11 A unit whose nameplate is on in the game has no name over its head, whatever is ticked under Names. That includes nameplates NOH is hiding, as it does for any nameplate in the game.
- 2.12 If the player turns a type's nameplates off in the game, NOH unticks that type under Reveal For. One game setting can cover several types, and then all of them are unticked.
- 2.13 Each type under Reveal For has a combat icon, two crossed swords, that is either on or off. Clicking it switches it. It goes by whether the unit is in combat, not the player. While the type is unticked the icon is disabled, and it keeps its setting for when the type is ticked again.
  - On: NOH works in combat for that type. Its nameplates stay hidden until hovered, as they do out of combat.
  - Off: NOH leaves units of that type alone while they are in combat, so their nameplates show without hovering. The icon has a red NO symbol (a circle with a diagonal line) over it.
  - It is on by default for the friendly types, and off for Neutral NPCs, Enemy Players, Enemy Pets & Minions and Enemy NPCs.
  - Its tooltip names the type: "Use NOH for Friendly Players in combat." while it's on, and "Don't use NOH for Friendly Players in combat." while it's off. It has no tooltip while disabled.
- 2.14 In dungeons and raids the game locks the nameplates of friendly units. One that is on stays above its unit, and hovering that unit shows nothing at the cursor.
- 2.15 The exception to 2.1: if the nameplates of a unit's type are turned off in the game and its name shows over its head instead, hovering it shows nothing at the cursor. If its name doesn't show either, hovering works as usual. The rest of its group still appears (4.2).

## 3. How the hover nameplate looks

- 3.1 With ForeverUI's nameplates on, it looks like a ForeverUI nameplate and follows ForeverUI's look settings. ForeverUI's rules about which units get nameplates don't apply to it, or to the selected unit's, whether or not its type is ticked.
- 3.2 Otherwise it looks like the game's own nameplate, with name, level, health bar and cast bar, following the game's size, class colour and Only Show Names settings.
- 3.3 When a glow would overlap information on the nameplate, that content is shifted to clear it (1.2).
- 3.4 If ForeverUI shows tooltips at the cursor, its tooltips for units in the world are hidden while NOH is on.

## 4. Group Focus

- 4.1 There are three groups, all ticked by default:
  - Friends: your friends list and Battle.net friends.
  - Guild Members.
  - Party Members: your party, or in a raid the others in your own group of five.
- 4.2 Hovering a member of a ticked group shows that member's nameplate at the cursor, and the nameplate of every other nearby member of that group above their heads. They all disappear when the mouse leaves.
- 4.3 Hovering someone in several ticked groups shows the members of all of those groups.
- 4.4 If the member under the mouse is already showing a nameplate, it stays above them (1.1), and the rest of their group still appears.
- 4.5 Modifier keys apply to this as they do to any hover.
- 4.6 Group Focus overrides Reveal For: hovering a member shows the rest of their group even if Friendly Players is unticked there.

## 5. Always On and Hide Others

An option of Group Focus, off by default. It can't be ticked while no group is ticked. Unticking the last group unticks it too.

### 5a. While it's on

- 5.1 Every nearby member of a ticked group has their nameplate showing above them all the time. No hovering or modifier key is needed. It stays there when they are hovered (1.1). Ignored contexts are the exception (7.2).
- 5.2 That nameplate is drawn as the game's settings say: a full nameplate with Only Show Names off, just the name with it on. Changing the setting takes effect straight away.
- 5.3 The nameplates of outsiders are hidden. Hovering an outsider shows theirs, as in section 2.
- 5.4 Your target, NPCs and enemies aren't affected. Only what the game's Friendly Player Nameplates setting covers is.
- 5.5 A hidden outsider has no name over their head either (2.11).
- 5.6 Someone who becomes a member (joins your party, say) gets their nameplate within moments. Someone who stops being one is hidden just as quickly.

### 5b. The game settings

- 5.7 Group Focus, and this option with it, needs the game's Always Show Nameplates and Friendly Player Nameplates on. Ticking this option turns on whichever is off.
- 5.8 Unticking it leaves the game's settings on. Members' nameplates go back to showing on hover, and everyone else's follow Reveal For.
- 5.9 The game refuses these changes in combat, so the settings are unavailable in combat (8.7).
- 5.10 While a group is ticked and either setting is off, NOH shows a warning on the settings page and the minimap button, and offers a Fix Now button at the top of the page, under the description, in a box with a dark red outline and a short explanation. The button turns on what's missing, and ticks Friendly Players and Friendly Pets & Minions again under Reveal For if turning the setting off had unticked them. The player can ignore the warning. NOH gives no other warnings about game settings.
- 5.11 If either setting is switched off during play while a group is ticked, a chat message says so once.

### 5c. While it's off

- 5.12 Members' nameplates show on hover as in section 4.

## 6. Glow

- 6.1 Each group has its own glow switch, on by default, which works only while the group is ticked. One group can have the glow while another is shown without it. Its tooltip names the group: "Apply a highlight to each member of Friends." while it's on, and "Don't highlight members of Friends." while it's off. It has no tooltip while disabled.
- 6.2 A member's nameplate glows whenever it's visible, whether it shows because of NOH, the game or ForeverUI.
- 6.3 Friends glow magenta, Guild Members green, Party Members blue. Someone in several groups gets all their colours in one glow, in equal shares. With the game's Colorblind Mode on, the game's adjustable item-quality colours are used: Epic, Uncommon and Rare.
- 6.4 The glow goes round everything the nameplate is showing, or just the name when that's all there is. It follows the nameplate's size. It is drawn at the same depth as the nameplate it belongs to.
- 6.5 There is a set of glow designs to choose from, which grows over time. Each has its own Speed and Intensity settings. The chosen design applies to every group.
- 6.6 Each design has a live preview that uses the colours of the groups now glowing. Clicking one chooses it. Starring one adds it to a Favorites row at the top.

## 7. Ignored

- 7.1 The contexts are Raids, Dungeons and Cities. None is ticked by default. The description under Ignored says why a player would tick them. Cities are only the major ones: Stormwind, Ironforge, Darnassus, Orgrimmar, Thunder Bluff and Undercity. Inns and smaller towns, such as the Crossroads, don't count.
- 7.2 In a ticked context NOH steps aside: nothing shows on hover or through Always On and Hide Others, and NOH hides nothing the player's own settings would show. This starts the moment the context begins and ends the moment it's over.
- 7.3 What shows then is what the player's own game settings, as they were before NOH changed them, would show. So nameplates never suddenly appear everywhere because of NOH. NOH puts those settings back for as long as the context lasts. If the player is in combat when the context begins or ends, the settings change once combat is over, and until then NOH keeps hiding the nameplates those settings wouldn't show.
- 7.4 Ignored overrides both Reveal For and Group Focus.

## 8. Controls

- 8.1 NOH can be turned on or off by right-clicking the minimap button, with `/noh toggle`, `/noh on` or `/noh off`, or with a key binding.
- 8.2 While it's off, it does nothing: no hover nameplates, glows or hidden nameplates, and ForeverUI's tooltips are back.
  - Turning it off also puts back the game settings NOH had turned on, as they were. Turning it on again turns them back on. If the player changed one in the meantime, their choice stays.
  - In combat the game refuses these changes, so they wait until combat ends, and what NOH was hiding stays hidden until then.
- 8.3 Left-clicking the minimap button, or typing `/noh`, opens or closes the settings. Dragging the button moves it round the minimap.
- 8.4 `/noh reset` puts every NOH setting back to its default, and puts back the game settings NOH had turned on.
- 8.5 Every change on the settings page takes effect at once, without a reload.
- 8.6 Pop Out moves the page into its own window, which can be moved and resized. Dock puts it back. The choice is remembered. When the game's Menu is dismissed while the window is open, the window comes to the front and gets the focus, so the next Escape closes it.
- 8.7 NOH's settings are unavailable in combat, and become available again as soon as combat ends:
  - The pop-out window doesn't show. If it is open when combat starts, it closes, and it stays closed until the player opens it again.
  - With the settings in Options > AddOns, everything there is disabled, with a simple message explaining why.
  - With the settings popped out, the Open button in Options > AddOns is disabled, with a message explaining why.

## 9. Limits set by the game

- 9.1 The game has at most 40 nameplates at a time, hidden ones included, and add-ons can't choose who gets them.
- 9.2 In dungeons and raids, friendly players' nameplates are locked away from add-ons. With those contexts unticked, NOH can't hide them, show them or make them glow there.

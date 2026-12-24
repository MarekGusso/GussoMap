# Gusso Map

The world map of WoW: Forever, seamless, in a window of its own. Zoom from the whole world into a zone and on into the next without the map ever switching. **M** opens it; Blizzard's map with your quest log stays on **L**. In a battleground or an arena, **M** opens Blizzard's map: it shows you, your team and the flags there, and the game tells addons nothing of where you are in one.

It never touches Blizzard's map, so it can't cause "Interface action failed" there, and it opens at once: art loads only for what's in view.

## Features

- **One seamless map** – the world, the continents, every zone and city. Unexplored areas shown, dimmed or hidden. Terrain from the minimap and cave maps when you zoom far in.
- **Your quests' areas** – where to kill, loot or use things for each quest, shaded as on Blizzard's map, and on the minimap too. Where Questie shows nothing for a quest of yours (one it doesn't know, its objective icons turned off, a dungeon's), the game's own marker for it, as on Blizzard's map; the quest's page and Navigate go there, and the quest you navigate to shows at any zoom. Point at an area for its quest and what's left to do there, click it for the quest's page and the arrow to it; point at a quest in the list or at its icon and its area lights up. On the minimap, point at an area for its quest, click it for the quest's page and the arrow to it.
- **Quests from every zone** (with Questie) – what to pick up, your objectives, where to turn in, with Questie's own tooltips. The quest you navigate to sits on Blizzard's gold ring, as on Blizzard's map. NPCs' patrol paths, as Questie draws them on the minimap, in its colours; point at an NPC's icon and its path lights up.
- **Your quest list beside the map** – quest pages with objectives and rewards; track, navigate (the game's waypoint and arrow), share, link and abandon; Shift+click a quest – in the list, or its area or icon on the map – to track it or stop tracking it (with the chat line open: its link, as in Blizzard's quest log); completed quests grouped by where they're turned in, and on a quest's page who takes it and where (click: there on the map; a grey ? there while it isn't done yet); quest items you can buy at the auction house; the items a quest has you use, with their icons – click one to use it (out of combat); search by quest, item, zone or NPC. A quest you pick up is navigated to and tracked at once, and the map opened within 20 seconds of picking it up opens on it – its page, where to go and where to hand it in (all settings).
- **Dungeons and raids** – entrances with their level ranges. Click one for its map with the bosses, their loot and the dungeon's quests. Inside a dungeon the map shows where you are – your arrow on the floor you're on (Hyjal Summit and The Barrow Deeps have maps drawn for Gusso Map, floor by floor; Forever's own dungeons one of the game's own minimap tiles: outdoors the terrain, indoors the rooms, those over your head left out) – and the bosses killed this run. You're followed from the moment you come in, the map closed too, so it opens on you at once: WoW Forever tells addons nothing of where you are inside, so the game's navigation is turned to flight masters in turn, and you're found from where its marker stands on the screen. What you have the game guide you to meanwhile waits till you're out (a setting turns this off: then you're looked for while the map is open). Where a map has no place for a boss, Alt-click it in the list standing by it once you're found: its skull's there on the map from then on (Alt-Shift-click takes it away). The wheel zooms it, a drag moves it.
- **Flight masters** – the ones you know in colour. Click one, then another: the route and the flight time.
- **Boats and zeppelins** – where they go, and their routes. Click one to jump to the other end.
- **Townsfolk** – vendors, repairs, innkeepers, bankers, mailboxes, auctioneers, stable masters, trainers, spirit healers and rare mobs (from Questie's database).
- **Library books** – where each one lies (from Questie's database): bright the ones still to find, dim the ones you have or have taken in. Point at one for the book and your librarian, click it for the arrow to it.
- **Herbs, ore, fishing spots** (with GatherMate2) – the nodes GatherMate2 shows on Blizzard's map, as you've set it up there: by default your own professions'. Zoomed out, a kind's nodes near one another are one icon; zoom in for each one.
- **Gathering routes** (with GatherMate2) – the pick by *Find me* in the title bar: of what GatherMate2 has in the zone in view (Rich Thorium Vein, Heavy Thorium Vein …), tick what you gather there, and a loop goes through all of it, the shortest found – on the map with its nodes, and on the minimap round you as you go. Kept for each zone.
- **Guild and friends** – who's online, and where. Your location is shared with your guild and your friends who use Gusso Map or OpenMap - never with anyone else, and never from a dungeon, raid or battleground (you can turn it off in the settings).
- **Your corpse** – while you're dead, where your body lies, as on Blizzard's map; out of view, an arrow at the edge points to it.
- **Pins, waypoints and search** – Ctrl+click for a pin, click it for the game's waypoint; search for zones, dungeons and flight masters; the arrow in the title bar finds you.
- **A guard's directions** – ask a town's guard where something is: the game's flag for it on the map too, an arrow at the edge when it's out of view, gone once you're there.
- **Settings** – the gear in the map's title bar, or `/gmap settings`.

## Optional addons

Gusso Map works on its own. With these it shows more:

- **Questie** – quests on the map, NPC patrol paths, the items your quests have you use, townsfolk, rare mobs, library books
- **HandyNotes** – its plugins' icons, with their own tooltips
- **GatherMate2** – herbs, ore and fishing spots, with its own icons
- **ForeverDungeonJournal** – bosses, loot and quests in dungeons, and the maps of Forever's new dungeons

## Commands

- `/gmap` – open or close the map
- `/gmap me` – the map on you, and a ping where you are (the arrow in the map's title bar does the same)
- `/gmap settings` – the settings
- `/gmap m` – whether M opens this map or Blizzard's
- `/gmap reset` – the window back in the middle of the screen
- `/gmap pins`, `/gmap clearpins` – your pins
- `/gmap navtest` – once, outdoors: learns how wide your camera sees, so you're found in dungeons to a yard or two (stand still, turn the camera round with the right mouse button in small steps, holding it still a second or two after each, for a minute and a half)
- `/gmap where` – in a dungeon: how finding you goes; `/gmap navlog` – keep a log of it, for when it doesn't find you (off at first)

## Credits

- Map data (places, flight paths, dungeon maps and bosses, minimap tiles and caves, zone masks): [OpenMap](https://github.com/openmap-world/openmap), MIT License – see `GussoMap/OpenMapData/LICENSE.txt`.
- Where each dungeon floor lies in its instance, and the flight masters' spots (`DungeonFrames.lua`): from the game's own tables (WoW Classic 5.5.4, WoW Forever 1.60.1), as [wow-dbc-archive](https://github.com/Vladinator/wow-dbc-archive) has them, by `tools/dungeon_frames.py`.
- The maps of Forever's other new dungeons (`DungeonTiles.lua`): the game's own minimap tiles and where they lie, read from the game's files (its WDT, ADT and WMO files, by `tools/casc_local.py`) and its WMOMinimapTexture table, by `tools/dungeon_tiles.py`. The tiles themselves are the game's, drawn from the game.
- The maps of Forever's raids, Hyjal Summit and The Barrow Deeps (`Media/Raids`, `RaidMaps.lua`): drawn for Gusso Map from how the raids are built – their ground, buildings, caves and water, read from the game's files – by the scripts in `tools/raidmaps`. Which boss is fought where: the raid guides.
- The map art is Blizzard's, from the game itself.
- The maps of Forever's new dungeons are ForeverDungeonJournal's, shown when it's installed; they aren't part of Gusso Map.
- Where the library books are, and the townsfolk, come from Questie's database (QuestieDB), read while the game runs; GatherMate2's nodes and icons are its own, shown when it's installed. None of it is part of Gusso Map.

## License

MIT – see `LICENSE`.

## Development

- `GussoMap/` – the addon, exactly as it goes into `Interface\AddOns`.
- `gmap_test/` – tests in a mock client: `lua5.1 gmap_test/test_mods.lua GussoMap` and `lua5.1 gmap_test/test_map.lua GussoMap`.

## Releasing

1. Set the new version in `GussoMap/GussoMap.toc` (`## Version`) and `GussoMap/GussoMap.lua` (`VERSION`).
2. Add a `## <version>` section to `CHANGELOG.md`: it becomes the file's changelog on CurseForge.
3. Push it to the branch `release` (`git push origin main:release`), or make the tag `v<version>` on GitHub. GitHub Actions runs the tests, packages `GussoMap-<version>.zip`, uploads it to CurseForge (WoW Forever, with the repository secret `CURSEFORGE`) and makes the GitHub release `v<version>`. A tag `cf/<version>` marks it done; a version out already is left alone. A failed run leaves its log on the branch `ci-log`.

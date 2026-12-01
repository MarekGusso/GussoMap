#!/usr/bin/env python3
"""Where each dungeon floor of OpenMapData/DungeonMaps.lua lies in its instance's world, the names of
the places on it, and the flight masters' spots: GussoMap/DungeonFrames.lua.

The floors are Blizzard's maps of the instances from the UiMap tables of WoW Classic 5.5.4 (the game
WoW Forever has none): each floor's map is found by its art (the same 12 tiles), its frame is the box of
the instance's world its assignments map onto the picture (UiMapAssignment), its names are those of the
rooms (WMO groups) assigned to it (WMOAreaTable) and the floor's own (UiMapGroupMember). The flight
masters are WoW Forever's own (TaxiNodes, with their heights).

Usage: dungeon_frames.py <classic tables dir> <forever tables dir> (CSV exports of the client tables, as
github.com/Vladinator/wow-dbc-archive has them: release/wow_classic_latest, release/wow_forever_latest)
"""
import collections
import csv
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
MAPS = os.path.join(HERE, "..", "GussoMap", "OpenMapData", "DungeonMaps.lua")
OUT = os.path.join(HERE, "..", "GussoMap", "DungeonFrames.lua")
JUNK = re.compile(r"\[UNUSED\]|OLD$|^zz|DONT|DO NOT", re.I)


def rows(d, name):
    with open(os.path.join(d, name + ".csv"), newline="", encoding="utf-8") as f:
        return list(csv.DictReader(f))


def our_floors():
    """{ instance: [ (tiles tuple, name), ... ] } in DungeonMaps.lua's order"""
    out, inst = collections.OrderedDict(), None
    for line in open(MAPS, encoding="utf-8"):
        m = re.match(r"\s*\[(\d+)\] = \{", line)
        if m:
            inst = int(m.group(1))
            out[inst] = []
            continue
        m = re.search(r"tiles = \{ ([\d, ]+) \}", line)
        if m and inst is not None:
            tiles = tuple(int(t) for t in m.group(1).split(","))
            name = re.search(r'name = "([^"]*)"', line)
            out[inst].append((tiles, name.group(1) if name else None))
    return out


def num(v):
    f = float(v)
    return int(f) if f == int(f) else round(f, 3)


def fmt(v):
    v = num(v)
    return str(v)


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    classic, forever = sys.argv[1], sys.argv[2]
    art_of = collections.defaultdict(list)
    for r in rows(classic, "uimapxmapart"):
        art_of[int(r["UiMapID"])].append(int(r["UiMapArtID"]))
    tiles_of_art = collections.defaultdict(dict)
    for r in rows(classic, "uimaparttile"):
        if r["LayerIndex"] == "0":
            tiles_of_art[int(r["UiMapArtID"])][(int(r["RowIndex"]), int(r["ColIndex"]))] = int(r["FileDataID"])
    by_tiles = {}
    for ui, arts in art_of.items():
        for a in arts:
            t = tiles_of_art.get(a)
            if t and len(t) == 12:
                key = tuple(t[(row, col)] for row in range(3) for col in range(4))
                by_tiles.setdefault(key, ui)
    assigns = collections.defaultdict(list)
    for r in rows(classic, "uimapassignment"):
        assigns[int(r["UiMapID"])].append(r)
    wmo_names = collections.defaultdict(set)
    area_names = {}
    for r in rows(classic, "areatable"):
        area_names[int(r["ID"])] = r["AreaName_lang"]
    for r in rows(classic, "wmoareatable"):
        name = (r["AreaName_lang"] or area_names.get(int(r["AreaTableID"]), "")).strip()
        if name and not JUNK.search(name):
            wmo_names[int(r["WMOGroupID"])].add(name)
    floor_name = {}
    for r in rows(classic, "uimapgroupmember"):
        floor_name[int(r["UiMapID"])] = r["Name_lang"]

    lines, missing = [], []
    for inst, floors in our_floors().items():
        out = []
        for i, (tiles, name) in enumerate(floors, 1):
            ui = by_tiles.get(tiles)
            mine = [r for r in assigns.get(ui, []) if int(r["MapID"]) == inst]
            if not ui or not mine:
                missing.append((inst, i, name, ui))
                out.append(None)
                continue
            boxes = collections.Counter(
                (r["UiMin[0]"], r["UiMin[1]"], r["UiMax[0]"], r["UiMax[1]"], r["Region[0]"], r["Region[1]"], r["Region[3]"], r["Region[4]"])
                for r in mine if float(r["Region[0]"]) > -19000)
            box = boxes.most_common(1)[0][0]
            names = set()
            for r in mine:
                names |= wmo_names.get(int(r["WMOGroupID"]), set())
                a = int(r["AreaID"])
                if a and area_names.get(a) and not JUNK.search(area_names[a]):
                    names.add(area_names[a].strip())
            if floor_name.get(ui):
                names.add(floor_name[ui])
            out.append((ui, box, sorted(names, key=str.lower)))
        lines.append((inst, out))

    taxi = []
    for r in rows(forever, "taxinodes"):
        c = int(r["ContinentID"])
        if c in (0, 1):
            taxi.append((int(r["ID"]), num(r["Pos[0]"]), num(r["Pos[1]"]), num(r["Pos[2]"]), c, r["Name_lang"]))

    w = []
    w.append("-- Generated by tools/dungeon_frames.py from the game's own tables (WoW Classic 5.5.4's maps of the dungeons,")
    w.append("-- WoW Forever 1.60.1's flight masters); regenerate rather than edit.")
    w.append("-- DungeonFrames[instance mapID][floor, as OpenMapData\\DungeonMaps.lua has it] = { x0, y0, x1, y1 (the box of the")
    w.append("--   instance's world, yards, its picture shows: x north, y west), u0, v0, u1, v1 (where on the")
    w.append("--   picture, 0..1, when not all of it), names = the places on it, as the game names them where you are }; false:")
    w.append("--   a floor of the game's whose box isn't known")
    w.append("-- TaxiSpots[node] = { x, y, z (yards), continent (0 Eastern Kingdoms, 1 Kalimdor) }")
    w.append("")
    w.append("local _, ns = ...")
    w.append("")
    w.append("ns.DungeonFrames = {")
    for inst, out in lines:
        w.append("\t[%d] = {" % inst)
        for f in out:
            if not f:
                w.append("\t\tfalse,")
                continue
            ui, box, names = f
            u0, v0, u1, v1, x0, y0, x1, y1 = box
            parts = [fmt(x0), fmt(y0), fmt(x1), fmt(y1)]
            if (num(u0), num(v0), num(u1), num(v1)) != (0, 0, 1, 1):
                parts += [fmt(u0), fmt(v0), fmt(u1), fmt(v1)]
            w.append("\t\t{ %s, names = { %s } }, -- %d" % (", ".join(parts), ", ".join(lua_str(n) for n in names), ui))
        w.append("\t},")
    w.append("}")
    w.append("")
    w.append("ns.TaxiSpots = {")
    for nid, x, y, z, c, name in sorted(taxi):
        w.append("\t[%d] = { %s, %s, %s, %d }, -- %s" % (nid, x, y, z, c, name))
    w.append("}")
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(w) + "\n")
    for m in missing:
        print("no frame:", m, file=sys.stderr)
    print("floors:", sum(len(o) for _, o in lines), "missing:", len(missing), "taxi:", len(taxi))


main()

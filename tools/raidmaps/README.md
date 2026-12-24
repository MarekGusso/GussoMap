# The raids' maps

How the maps of Hyjal Summit and The Barrow Deeps (`GussoMap/Media/Raids`, and the ground's heights in
`GussoMap/RaidMaps.lua`) are made: from how the raids are built, read from the game's own files, drawn as the game's
dungeon maps look. None of the game's files, pictures or textures are in here, nor in the maps: only shapes and heights.

Needs Python 3 with numpy, scipy, OpenCV and Pillow, gcc, and an install of WoW Forever. In an empty folder:

```sh
export WOW_DATA="<World of Warcraft>/Data"        # WOW_BUILD (wowf) and WOW_KEYS, if need be: see geo.py
T=<this folder>
# 1. the raids, read: ground, water, buildings, caves; what stands about; what the ground is made of
python3 $T/export.py hyjal 7096265 -6050 3300 -4150 5900
python3 $T/ground_tex.py hyjal 7096265 -6050 3300 -4150 5900
python3 $T/props.py hyjal 7096265 -6050 3300 -4150 5900
python3 $T/export.py pinnacle 7096265 -6400 12400 -3100 16000
python3 $T/export.py barrow 7642759 -700 -1300 2100 1500
python3 $T/props.py barrow 7642759 -700 -1300 2100 1500
# 2. drawn: 2048 x 1365 each
python3 $T/hyjal.py; python3 $T/under.py 2048 under; python3 $T/under.py 2048 ante; python3 $T/pinnacle.py
python3 $T/barrow.py 2048 1; python3 $T/barrow.py 2048 2
# 3. the game's textures (BLP2, DXT1), and the ground's heights (ground.json: put into RaidMaps.lua by hand)
python3 $T/make.py <GussoMap folder>
python3 $T/ground.py
```

- `geo.py`, `wmo.py`: the game's files (WDT, ADT; WMO and where they're placed); `../casc_local.py` takes them from the install.
- `base.py`, `rast.c`: a box of the world as a picture, triangles and heights on it. `art.py`: paper, ink, washes, worn edges.
- `cave.py`: rooms and caves from above; `decor.py`: ornaments on the floors, trees.
- `bc1.py`: a picture as a texture of the game's, with its smaller copies.

Each picture's box of the world is the floor's in `RaidMaps.lua`: north up, so a place in the raid is a place on it.

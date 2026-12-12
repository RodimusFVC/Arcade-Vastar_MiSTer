#!/usr/bin/env python3
"""Generate MRAs for the Vastar core straight from MAME source. Engine: RodimusCoresMaster_MiSTer/tools/mra_lib.py
(its docstring has the release layout, the ioctl index map and the game-ID block).

Index 0 = the load map of rtl/dispatcher/rom_loader.sv (selector): main CPU 00000, sub / audio CPU 08000, FG tiles
0A000, sprites 0C000, BG tiles 10000 / 12000, colour PROMs 14000 (R / G / B) + unknown PROM 14300; the OVG-40c video
board's gfx shares the FG tile + sprite 0 blocks (0A000-0CFFF), its PROM 14400 (Zodiack board: main CPU C000-CFFF
loads at main ROM 5000). Game-ID byte 0 = board config (Arcade-Vastar.sv): [0] rot_flip, [1] OVG-40c video board,
[2] Zodiack board, [3] Percussor board, [4] horizontal, [5] Marine Boy board, [6] Funky Bee board, [7] Espial video board (with [2] Zodiack CPU board); per set (Vastar /
Zodiack boards: HW-proven values, kept as they were; Orca boards: from MAME ROT, [0] = ROT90 -> rotate_ccw 0).
Marine Boy board (marineb.cpp): main CPU 00000, tiles 10000-13FFF (bgtile blocks), sprites 0C000-0FFFF (sprite
blocks, plane 1 at +2000), colour PROMs 14000-141FF (R / G blocks); byte 3 = screen variant (MB_VARIANT).
Funky Bee board (funkybee.cpp): main CPU 00000, gfx bank 1 / 2 = 10000 / 12000 (bgtile blocks), PROM 14000.
Espial board (espial.cpp, Zodiack CPU board layout): main CPU as Zodiack (C000 at 5000), audio CPU 08000, tiles 10000,
sprites 0C000 (sprite0 block), PROMs 14000; byte 3 bit 0 = Net Wars.
Hiscore: Vastar / Planet Probe = the HW-proven index-3 blocks (fixed START_WAIT; pprobe + its fg video RAM bytes);
Orca boards = hiscore.dat (mra_lib) with START_WAIT from the init frame measured in the sim (HISCORE_INIT_FRAME) at the
board's own frame rate (MB_FRAME_HZ / VS_FRAME_HZ).

Usage:
    gen_mra.py <releases_dir> [set ...]      (no sets: every working supported set)
    gen_mra.py --check                       every GAME() in DRIVERS accounted for, every ROM_START parsed
"""
import sys
sys.path.insert(0, "/Work/Projects/RodimusCoresMaster_MiSTer/tools")
import mra_lib

# board config byte per set (game-ID byte 0)
CONFIG = {"vastar": 0x00, "vastar2": 0x01, "vastar3": 0x01, "vastar4": 0x01, "pprobe": 0x01, "dogfightp": 0x02,
          "zodiack": 0x06, "dogfight": 0x06, "percuss": 0x0E, "moguchan": 0x0E, "bounty": 0x1E, "bounty2": 0x1E}

# Marine Boy board: game-ID byte 3 = the driver's screen_update / layout variant (marineb_board.sv flags2)
MB_VARIANT = {"marineb": 0, "changes": 1, "springer": 2, "hoccer": 3, "hopprobo": 4, "wanted": 5, "bcruzm12": 6}

# hiscore (index 3 header + entries, index 4 NVRAM size), HW-proven blocks of the earlier hand MRAs
HISCORE = {"vastar": ("00 00 FF FF 00 FF 00 02 00 02 00 01 11 11 00 00", ["00 00 F1 27 00 86 00 16"], 134),
           "pprobe": ("00 00 FF FF 00 FF 00 02 00 02 00 01 11 11 00 00",
                      ["00 00 F3 80 00 45 00 15",
                       # fg video RAM bytes of the hiscore.dat entry (2026-12-12 hiscore pass; Vastar_CPU hs_fg path)
                       "00 00 CD 9E 00 01 00 00", "00 00 CD BE 00 01 00 00", "00 00 CD DE 00 01 03 03",
                       "00 00 CD FE 00 01 01 01", "00 00 CE 1E 00 01 01 01", "00 00 CE 3E 00 01 01 01",
                       "00 00 CE 5E 00 01 01 01"], 76)}
HISCORE_SET = {"vastar": "vastar", "vastar2": "vastar", "vastar3": "vastar", "vastar4": "vastar", "pprobe": "pprobe"}


MB_FRAME_HZ = 6.0e6 / (384 * 260)        # Marine Boy board raster
VS_FRAME_HZ = 6.144e6 / (384 * 264)      # Vastar_CPU raster (Zodiack / Espial boards) and the Funky Bee board


class Core(mra_lib.Core):
    RBF = "Vastar"
    FILE_NAME = {"wanted": "Wanted (Sigma)"}   # Sega's Wanted (SegaVICDual core) ships the same title
    CLK_HZ, FRAME_HZ = 49152000, VS_FRAME_HZ
    # last boot-time write into the hiscore.dat ranges, measured in the sim (verilator --wrange, 2026-12-12; this board's
    # own boot timing: Espial runs ~5 frames behind MAME)
    HISCORE_INIT_FRAME = {"marineb": 16, "changes": 12, "springer": 16, "hoccer": 5, "hoccer2": 5, "bcruzm12": 1361,
                          "hopprobo": 75, "wanted": 3, "funkybee": 20, "skylancr": 26, "espial": 132, "netwars": 92,
                          "zodiack": 118, "dogfight": 158, "dogfightp": 116, "percuss": 108, "moguchan": 97, "bounty": 19}
    HISCORE_FROM = {"espialj": "espial", "espialn": "espial"}     # same table, same boot writes (MAME tap 2026-12-12)
    MRA_TIMESTAMP = "20261211000000"
    DRIVERS = ["vastar.cpp", "zodiack.cpp", "marineb.cpp", "funkybee.cpp", "espial.cpp"]
    ARTWORK = False
    REGIONS = {
        "maincpu":        (0x00000, 0x8000),
        "sub":            (0x08000, 0x2000),
        "fgtiles":        (0x0A000, 0x2000),
        "sprites":        (0x0C000, 0x4000),
        "bgtiles0":       (0x10000, 0x2000),
        "bgtiles1":       (0x12000, 0x2000),
        "vasvid:proms":   (0x14000, 0x300),
        "vasvid:unkprom": (0x14300, 0x100),
        "videopcb":       (0x0A000, 0x3000),               # OVG sets: in the fgtile + sprite0 blocks (no Vastar video)
        "videopcb:proms": (0x14400, 0x40),
        "tiles":          (0x10000, 0x4000),               # Marine Boy board: in the two bgtile blocks
        "proms":          (0x14000, 0x200),                # Marine Boy board: PROM R / G blocks (Funky Bee: R block)
        "gfxbank1":       (0x10000, 0x2000),               # Funky Bee board: bgtile blocks
        "gfxbank2":       (0x12000, 0x2000),
    }
    # own block each: the main CPU and the sub (audio) CPU read their ROMs in the same clock as the video
    ROM_PARALLEL = {"maincpu": "main CPU ROM (eprom_32k), read with the sub CPU and video ROMs",
                    "sub": "sub / audio CPU ROM (eprom_8k), read with the main CPU and video ROMs"}
    SUPPORTED = {
        ("vastar", "empty_init"): 0,
        ("dogfightp", "empty_init"): 0,
        ("zodiack", "empty_init"): 0,
        ("percuss", "empty_init"): 0,
        **{(m, "empty_init"): 0 for m in MB_VARIANT},
        ("funkybee", "empty_init"): 0,
        ("espial", "empty_init"): 0,
        ("netwars", "empty_init"): 0,
    }
    # board ports (Vastar_CPU in_ports slots): Vastar CPU 2 reads P1 / P2 / SYSTEM, the AY reads DSW1 / DSW2;
    # the Zodiack board reads IN0 (6083) / IN1 (6084) / DSW0 (6081) / DSW1 (6082); Marine Boy board P1 / P2 / SYSTEM / DSW;
    # Funky Bee board IN0 / IN1 / DSW (AY port A) / IN2; Espial board = the Zodiack board's reads (6083 / 6084 / 6081 / 6082)
    PORTS_BY_MACHINE = {m: [("IN1",), ("IN2",), ("IN0",), ("DSW1",), ("-",), ("-",)] for m in ("espial", "netwars")}
    PORTS = [("P1", "IN0"), ("P2", "IN1"), ("SYSTEM", "DSW0"), ("DSW1", "DSW"), ("DSW2", "IN2"), ("-",)]
    # button names as the earlier MRAs had them (owner's layout)
    BUTTONS_BY_MACHINE = {"vastar": {1: "Fire", 2: "Bomb"}, "dogfightp": {1: "Fire", 2: "Bomb"},
                          "zodiack": {1: "Fire"}, "percuss": {1: "Fire", 2: "Button 2"}}
    SERIES_BY_PARENT = {"vastar": ("Vastar", "Shooter"), "pprobe": ("Planet Probe", "Shooter"),
                        "zodiack": ("Zodiack", "Shooter"), "dogfight": ("Dog Fight", "Shooter"),
                        "percuss": ("The Percussor", "Shooter"), "moguchan": ("Mogu Chan", "Platform"),
                        "bounty": ("The Bounty", "Shooter"),
                        "marineb": ("Marine Boy", "Maze"), "changes": ("Changes", "Maze"),
                        "springer": ("Springer", "Platform"), "hoccer": ("Hoccer", "Sports"),
                        "bcruzm12": ("Battle Cruiser M-12", "Shooter"),
                        "funkybee": ("Funky Bee", "Shooter"), "skylancr": ("Sky Lancer", "Shooter"),
                        "espial": ("Espial", "Shooter"), "netwars": ("Net Wars", "Shooter")}

    def pre_place(self, segs, g, variant):
        """Zodiack board: main CPU C000-CFFF is main ROM 5000-5FFF (Vastar_CPU main_rom_a)"""
        if g["machine"] in ("zodiack", "percuss", "espial", "netwars"):
            for x in segs:
                if x["region"] == "audiocpu":
                    x["region"] = "sub"                 # the sub CPU ROM block (08000), as on the Vastar board
                if x["region"] == "maincpu" and x["dst"] >= 0xC000:
                    if x["dst"] + x["len"] > 0xD000:
                        raise SystemExit(f'{g["name"]}: {x["name"]} past C000-CFFF')
                    x["dst"] = 0x5000 + x["dst"] - 0xC000
        return segs

    def setup(self, g):
        """Zodiack board sets whose DSW0 has no switches (Zodiack, Mogu Chan): DSW1 stays DIP byte 1, as in the earlier
        MRAs (DSW0 = byte 0, idle), so saved DIP settings keep their meaning"""
        st = super().setup(g)
        if st["dip_ports"] == [3] and g["machine"] in ("zodiack", "percuss"):
            st["cfg"][10 + 3] = 1
            st["switches"] = [0x00] + st["switches"]
            st["dips"] = [(nm, ",".join(str(int(b) + 8) for b in bits.split(",")), ids, v) for nm, bits, ids, v in st["dips"]]
        return st

    def variant(self, g):
        board = 0x20 if g["machine"] in MB_VARIANT else 0x40 if g["machine"] == "funkybee" else \
            0x84 if g["machine"] in ("espial", "netwars") else 0
        if board:
            return board | (0x10 if g["rot"] == "ROT0" else 0) | (0x01 if g["rot"] == "ROT90" else 0)
        return CONFIG[g["name"]]

    def flags2(self, g):
        return 0x01 if g["machine"] == "netwars" else MB_VARIANT.get(g["machine"], 0)

    def hiscore_xml(self, g):
        k = HISCORE_SET.get(g["name"])
        if k is None:
            if g["machine"] in MB_VARIANT:
                self.FRAME_HZ = MB_FRAME_HZ
                try:
                    return super().hiscore_xml(g)
                finally:
                    self.FRAME_HZ = VS_FRAME_HZ
            return super().hiscore_xml(g)
        head, rows, size = HISCORE[k]
        body = "\n".join("            " + r for r in [head] + rows)
        return f"""
    <!-- Index 3: hiscore config, index 4: saved scores -->
    <rom index="3" md5="none">
        <part>
{body}
        </part>
    </rom>
    <rom index="4"></rom>
    <nvram index="4" size="{size}"></nvram>
"""


if __name__ == "__main__":
    Core().main(sys.argv)

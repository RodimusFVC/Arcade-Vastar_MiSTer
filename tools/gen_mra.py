#!/usr/bin/env python3
"""Generate MRAs for the Vastar core straight from MAME source. Engine: RodimusCoresMaster_MiSTer/tools/mra_lib.py
(its docstring has the release layout, the ioctl index map and the game-ID block).

Index 0 = the load map of rtl/dispatcher/rom_loader.sv (selector): main CPU 00000, sub / audio CPU 08000, FG tiles
0A000, sprites 0C000, BG tiles 10000 / 12000, colour PROMs 14000 (R / G / B) + unknown PROM 14300; the OVG-40c video
board's gfx shares the FG tile + sprite 0 blocks (0A000-0CFFF), its PROM 14400 (Zodiack board: main CPU C000-CFFF
loads at main ROM 5000). Game-ID byte 0 = board config (Arcade-Vastar.sv): [0] rot_flip, [1] OVG-40c video board,
[2] Zodiack board, [3] Percussor board, [4] horizontal; per set (HW-proven values, kept as they were).
Hiscore: the sets' HW-proven index-3 blocks (fixed START_WAIT), kept as they were.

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

# hiscore (index 3 header + entries, index 4 NVRAM size), HW-proven blocks of the earlier hand MRAs
HISCORE = {"vastar": ("00 00 FF FF 00 FF 00 02 00 02 00 01 11 11 00 00", ["00 00 F1 27 00 86 00 16"], 134),
           "pprobe": ("00 00 FF FF 00 FF 00 02 00 02 00 01 11 11 00 00", ["00 00 F3 80 00 45 00 15"], 69)}
HISCORE_SET = {"vastar": "vastar", "vastar2": "vastar", "vastar3": "vastar", "vastar4": "vastar", "pprobe": "pprobe"}


class Core(mra_lib.Core):
    RBF = "Vastar"
    MRA_TIMESTAMP = "20261211000000"
    DRIVERS = ["vastar.cpp", "zodiack.cpp"]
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
    }
    # own block each: the main CPU and the sub (audio) CPU read their ROMs in the same clock as the video
    ROM_PARALLEL = {"maincpu": "main CPU ROM (eprom_32k), read with the sub CPU and video ROMs",
                    "sub": "sub / audio CPU ROM (eprom_8k), read with the main CPU and video ROMs"}
    SUPPORTED = {
        ("vastar", "empty_init"): 0,
        ("dogfightp", "empty_init"): 0,
        ("zodiack", "empty_init"): 0,
        ("percuss", "empty_init"): 0,
    }
    # board ports (Vastar_CPU in_ports slots): Vastar CPU 2 reads P1 / P2 / SYSTEM, the AY reads DSW1 / DSW2;
    # the Zodiack board reads IN0 (6083) / IN1 (6084) / DSW0 (6081) / DSW1 (6082)
    PORTS = [("P1", "IN0"), ("P2", "IN1"), ("SYSTEM", "DSW0"), ("DSW1",), ("DSW2",), ("-",)]
    # button names as the earlier MRAs had them (owner's layout)
    BUTTONS_BY_MACHINE = {"vastar": {1: "Fire", 2: "Bomb"}, "dogfightp": {1: "Fire", 2: "Bomb"},
                          "zodiack": {1: "Fire"}, "percuss": {1: "Fire", 2: "Button 2"}}
    SERIES_BY_PARENT = {"vastar": ("Vastar", "Shooter"), "pprobe": ("Planet Probe", "Shooter"),
                        "zodiack": ("Zodiack", "Shooter"), "dogfight": ("Dog Fight", "Shooter"),
                        "percuss": ("The Percussor", "Shooter"), "moguchan": ("Mogu Chan", "Platform"),
                        "bounty": ("The Bounty", "Shooter")}

    def pre_place(self, segs, g, variant):
        """Zodiack board: main CPU C000-CFFF is main ROM 5000-5FFF (Vastar_CPU main_rom_a)"""
        if g["machine"] in ("zodiack", "percuss"):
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
        return CONFIG[g["name"]]

    def hiscore_xml(self, g):
        k = HISCORE_SET.get(g["name"])
        if k is None:
            return ""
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

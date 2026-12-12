<p align="center">
  <img src="Useful Information/Vastar.png" width="260">
  <img src="Useful Information/PlanetProbe.png" width="260">
  <img src="Useful Information/Zodiack.png" width="260">
  <img src="Useful Information/DogFight.png" width="260">
  <img src="Useful Information/ThePercussor.png" width="260">
  <img src="Useful Information/MoguChan.png" width="260">
  <img src="Useful Information/TheBounty.png" width="260">
  <img src="Useful Information/Espial.png" width="260">
  <img src="Useful Information/NetWars.png" width="260">
  <img src="Useful Information/MarineBoy.png" width="260">
  <img src="Useful Information/Changes.png" width="260">
  <img src="Useful Information/Springer.png" width="260">
  <img src="Useful Information/Hoccer.png" width="260">
  <img src="Useful Information/BattleCruiserM12.png" width="260">
  <img src="Useful Information/HopperRobo.png" width="260">
  <img src="Useful Information/Wanted.png" width="260">
  <img src="Useful Information/FunkyBee.png" width="260">
  <img src="Useful Information/SkyLancer.png" width="260">
</p>

<h1 align="center">Vastar FPGA Core</h1>

<p align="center">
  Arcade hardware implementation for MiSTer FPGA
</p>

---

## Overview

FPGA implementation of **Vastar (1983)** and the other Orca games of the early 1980s, on five arcade boards: the Vastar
board (also with the Orca OVG-40c video board, for the Dog Fight prototype), the Zodiack CPU board with the OVG-40c,
the Zodiack CPU board with the Espial video board, the Marine Boy board and the Funky Bee board. One core runs them all; the `.mra` you launch selects the game and its board.

This core targets MiSTer FPGA and aims for accurate gameplay behavior, video timing, and sound reproduction.

---

## Core Information

| Field        | Value |
|--------------|--------|
| Core Name    | Vastar |
| Developer    | Orca (and licensees) |
| Players      | 1–2 alternating |

## Games

18 games, plus 12 other versions in `_alternatives`:

| Game | Year | Genre | MAME set | Other versions (`_alternatives`) |
|------|------|-------|----------|----------------------------------|
| Vastar | 1983 | Shooter | `vastar` | Vastar (Set 2), Vastar (Set 3), Vastar (Set 4) |
| Planet Probe | 1985 | Shooter | `pprobe` | – |
| Zodiack | 1983 | Shooter | `zodiack` | – |
| Dog Fight | 1983 | Shooter | `dogfight` | Dog Fight (Orca, Prototype) |
| The Percussor | 1981 | Shooter | `percuss` | – |
| Mogu Chan | 1982 | Platform | `moguchan` | – |
| The Bounty | 1982 | Shooter | `bounty` | – |
| Espial | 1983 | Shooter | `espial` | Espial (Japan), Espial (Nova Apparate License), Espial (US?) |
| Net Wars | 1983 | Shooter | `netwars` | – |
| Marine Boy | 1982 | Maze | `marineb` | – |
| Changes | 1982 | Maze | `changes` | Changes (EME License), Looper |
| Springer | 1982 | Platform | `springer` | – |
| Hoccer | 1983 | Sports | `hoccer` | Hoccer (Earlier) |
| Battle Cruiser M-12 | 1983 | Shooter | `bcruzm12` | – |
| Hopper Robo | 1983 | Maze | `hopprobo` | – |
| Wanted | 1984 | Maze | `wanted` | – |
| Funky Bee | 1982 | Shooter | `funkybee` | Funky Bee (Bootleg, Harder) |
| Sky Lancer | 1983 | Shooter | `skylancr` | Sky Lancer (Esco Trading Co License) |

---

## Controls

Default MiSTer gamepad mapping:

| Games | D-Pad / Joystick | A | B | Select | Start | Right Shoulder | Left Shoulder |
|-------|------------------|---|---|--------|-------|----------------|---------------|
| Vastar, Planet Probe, Dog Fight (Prototype) | Move (8-way) | Fire | Bomb | Insert Coin | 1 Player Start | 2 Player Start | Pause |
| Espial, The Percussor, Mogu Chan, The Bounty | Move (8-way) | Fire | Button 2 | Insert Coin | 1 Player Start | 2 Player Start | Pause |
| Zodiack, Dog Fight, Marine Boy, Springer, Hoccer, Battle Cruiser M-12, Hopper Robo, Wanted, Funky Bee, Sky Lancer | Move (8-way) | Fire | – | Insert Coin | 1 Player Start | 2 Player Start | Pause |
| Net Wars | Move (4-way) | Fire | – | Insert Coin | 1 Player Start | 2 Player Start | Pause |
| Changes, Looper | Move (8-way) | – | – | Insert Coin | 1 Player Start | 2 Player Start | Pause |

---

## Features

- Arcade-accurate CPU timing
- Sprite priority and layer handling
- Five arcade boards in one core (Vastar, Zodiack + OVG-40c, Zodiack + Espial, Marine Boy, Funky Bee)
- High score saving support on every game
- Flip Screen option: the whole picture turned 180° in the core (HDMI and analog)
- MiSTer-compatible .mra provided
- Verified ROM definitions with checksums

---

## ROM Requirements

ROM files are **not included**.

To use this arcade core, you must provide legally obtained ROM files.

To simplify setup:

- `.mra` files are provided in the **Releases** section.
- The `.mra` specifies all required ROM files along with checksums.
- The ROM `.zip` filename corresponds to the naming convention used by the MAME project.

For setup instructions and environment configuration, refer to:

MiSTer Arcade ROM guide:  
https://github.com/MiSTer-devel/Main_MiSTer/wiki/Arcade-Roms

---

## Installation

1. Copy the core `.rbf` file to your MiSTer `/_Arcade/cores` folder.
2. Copy the `.mra` files to your MiSTer `/_Arcade` folder, including the `_alternatives` folder (other versions of
   the games).
3. Place the appropriate ROM `.zip` files in your `/games/mame` directory.
4. Launch the core from the MiSTer Arcade menu.

---

## Legal Notice

This project contains **no copyrighted game data**.

Users are responsible for obtaining and using ROM files in accordance with applicable laws.

Do not request ROM files in issues or discussions.

---

## Credits

FPGA core development: RodimusFVC 
Original arcade games © Orca and their licensees (Sesame Japan, Esco Trading, Eastern Micro Electronics,
Sigma Enterprises, Sega, Thunderbolt, Crux)

---

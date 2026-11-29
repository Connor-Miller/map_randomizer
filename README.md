# Map Randomizer

A [gen1recomp](https://github.com/bryanthaboi/gen1recomp) mod that shuffles where the doors and warps in Pokémon Gold, Silver and Crystal lead.

Status: scaffold. The `warp.destination` hook is wired up but still passes every warp through unchanged.

## Develop

The engine is checked out next to this repo at `~/source/repos/gen1recomp`. This repo's `mod/` folder is symlinked into it as `gen1recomp/mods/map_randomizer`.

```sh
cd ~/source/repos/gen1recomp
tools/reimport.sh crystal --identity crystal-dev --rom ~/source/repos/map_randomizer/.roms/pokecrystal11.gbc   # once; needs `love` on PATH
POKEPORT_DEV=1 scripts/run.sh                            # F5 hot-reloads, backtick opens the console, F10 opens the mod manager
python3 tools/modkit.py validate mods/map_randomizer --base imported
python3 tools/modkit.py gen2check mods/map_randomizer
python3 tools/modkit.py lint mods/map_randomizer
python3 tools/modkit.py pack mods/map_randomizer          # makes the installable zip
```

On a fresh machine, clone `bryanthaboi/gen1recomp` (branch `dev`) next to this repo, then link it in:
`ln -s ~/source/repos/map_randomizer/mod ~/source/repos/gen1recomp/mods/map_randomizer`.
On Windows, use `mklink /D` or copy the folder.

To test without running from source, install the release app and drop the packed zip into its mods folder.

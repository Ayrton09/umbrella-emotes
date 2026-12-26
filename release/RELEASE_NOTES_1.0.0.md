# Umbrella Emotes 1.0.0

175 dances and gestures for Counter-Strike: Source, 152 of them with music or sound effects, seen in third person.

## Install

Extract `umbrella-emotes-1.0.0.zip` into the `cstrike/` folder and change map with the server empty. Remove Fortnite Emotes Extended first: both plugins use the same commands.

If the server uses a FastDL, upload the content of `umbrella-emotes-1.0.0-fastdl.zip` to it. Players download about 53 MB the first time.

Dances are only allowed on `mg_`, `surf_`, `bhop_`, `xc_` and `deathrun_` maps by default. To allow them on every map, set `sm_emotes_maps ""` in `cfg/sourcemod/umbrella_emotes.cfg`.

## Included Files

```text
addons/sourcemod/plugins/umbrella_emotes.smx
addons/sourcemod/scripting/
addons/sourcemod/translations/umbrella_emotes.phrases.txt
addons/sourcemod/translations/es/umbrella_emotes.phrases.txt
models/umbrella_emotes/
sound/umbrella_emotes/
```

## Features

- 134 dances and 41 gestures, with a model that uses the proportions of the Counter-Strike: Source characters.
- `!dance` opens the menu, and `!dance floss` starts a dance by its name.
- Third person camera that follows the mouse, with the weapon and the crosshair hidden while dancing.
- Music that plays from the dancer and fades with distance. Each player can mute it, and the choice is saved.
- Jumping, ducking, shooting, using, buying or taking damage stops the dance. The traps and teleports of the map work on players who are dancing.
- Admins can make players dance with `sm_setdance` or from the admin menu.
- Plugins made for Fortnite Emotes Extended keep working through `fnemotes.inc`.
- Menu and dance names in English and Spanish.

## Notes

- Requires SourceMod 1.12 or newer. Counter-Strike: Source only.
- Built against SourceMod 1.12.0-git7265.
- Based on Fortnite Emotes Extended by Kodua, Franc1sco franug, TheBO$$ and Foxhound. 91 of the dances and gestures come from [[ActMod] More Emotes Fortnite](https://steamcommunity.com/sharedfiles/filedetails/?id=3567487307) by AhmedMake400, with permission of the author. The music and the dances belong to Epic Games.

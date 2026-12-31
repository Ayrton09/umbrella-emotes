# Umbrella Emotes

254 dances and gestures for Counter-Strike: Source, 231 of them with music or sound effects, seen in third person.

[![Umbrella Emotes video](https://img.youtube.com/vi/fNTiEtyOzMQ/hqdefault.jpg)](https://www.youtube.com/watch?v=fNTiEtyOzMQ)

- 213 dances and 41 gestures. The model uses the proportions of the Counter-Strike: Source characters, so bodies are not stretched while dancing.
- Looping dances run at the speed of their music, except Electro Shuffle and Eastern Bloc. The music plays from the dancer, fades with distance, and each player can mute it.
- Third person camera that follows the mouse. The weapon and the crosshair are hidden while dancing.
- Jumping, ducking, shooting, reloading, using, buying, dropping the weapon or taking damage stops the dance, and so does a new round. The player stays where he was, with everything as before.
- Doors, moving walls, push triggers and teleports of the map work on players who are dancing: the dance stops when they arrive, so dancing does not avoid a trap.
- The menu and the dance names are in English and Spanish.

Counter-Strike: Source only.

## Installation

Extract the zip into the `cstrike/` folder and change map with the server empty. If the server uses a FastDL, also upload the `models/umbrella_emotes` and `sound/umbrella_emotes` folders to it. Players download about 110 MB the first time, or 90 MB with the compressed files of a FastDL.

The config is created at `cfg/sourcemod/umbrella_emotes.cfg`.

Remove Fortnite Emotes Extended first: both plugins use the same commands. Plugins made for it keep working with this one.

## Commands

| Command | Access | Description |
|---|---|---|
| `sm_emotes`, `sm_emote`, `sm_dances`, `sm_dance` | Everyone | Opens the menu. With a name (`!dance floss`) starts that dance. Part of the name is enough. |
| `sm_setemote`, `sm_setemotes`, `sm_setdance`, `sm_setdances` `<#userid\|name> [dance name or number]` | Flag `b` | Makes players dance. Without a dance, a random one. Also in the admin menu, under Player Commands. |

## ConVars

| ConVar | Default | Description |
|---|---|---|
| `sm_emotes_enabled` | `1` | Enable the plugin. `0` stops every dance. |
| `sm_emotes_maps` | `mg_,surf_,bhop_,xc_,deathrun_` | Only allow dances on maps starting with these prefixes, separated by commas. Empty = all maps. On other maps nothing is downloaded. Changes apply on the next map. |
| `sm_emotes_when` | `0` | `0` = always, `1` = only during freeze time and after the round ends. |
| `sm_emotes_cooldown` | `4.0` | Seconds between two dances of the same player. `0` = no cooldown. |
| `sm_emotes_sounds` | `1` | Play the music and sounds. Goes back to `1` on every map and is not in the config file: put `sm_emotes_sounds 0` in the config of a map to keep its dances silent, or in `server.cfg` for all of them. |
| `sm_emotes_soundvolume` | `0.4` | Volume, from `0.0` to `1.0`. |
| `sm_emotes_soundlevel` | `75` | How far the music is heard, in decibels, from `50` to `100`. Higher = farther. |
| `sm_emotes_camera_height` | `56` | Height of the camera above the floor. |
| `sm_emotes_restore_view` | `1` | After a dance the player looks again where he was looking when it started. `0` = he looks where he left the camera. A teleport during the dance keeps its own direction. |
| `sm_emotes_admin_flag_menu` | empty | Admin flags needed for gestures. Empty = everyone. |
| `sm_dances_admin_flag_menu` | empty | Admin flags needed for dances. Empty = everyone. |

Dances are only allowed on fun maps by default. To allow them on every map, set this in `cfg/sourcemod/umbrella_emotes.cfg`:

```
sm_emotes_maps ""
```

## For developers

`addons/sourcemod/scripting/include/fnemotes.inc`:

- `fnemotes_IsClientEmoting(client)`: checks if a client is dancing.
- `fnemotes_OnEmote_Pre(client)`: return `Plugin_Handled` to block a dance. A plugin that holds the player still can release him here.
- `fnemotes_OnEmote(client)` and `fnemotes_OnEmoteEnd(client)`: a dance started or ended.

## Known limits

- Custom player models with their own proportions take the standard ones while dancing.
- If the client preferences database takes more than 5 seconds to answer, a player who muted the music can hear it until the answer arrives.
- A freeze bomb of Fun Commands that reaches a dancer can leave him free for up to one second. `sm_freeze` holds him all the time.
- The third person camera can see over corners and boxes. Use `sm_emotes_when 1` on competitive servers.

## Credits

Based on Fortnite Emotes Extended by Kodua, Franc1sco franug, TheBO$$ and Foxhound. Another 91 come from [[ActMod] More Emotes Fortnite](https://steamcommunity.com/sharedfiles/filedetails/?id=3567487307) by AhmedMake400, with permission of the author, and the last 79 of the list from [[ActMod] ounii's Fortnite Emote Pack](https://steamcommunity.com/sharedfiles/filedetails/?id=3798138855) by ounii, with permission of the author. The music and the dances belong to Epic Games.

## License

The plugin is [GPLv3](LICENSE). The dances and the music are not covered by it and belong to their owners.

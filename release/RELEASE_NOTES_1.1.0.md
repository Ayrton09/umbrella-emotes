# Umbrella Emotes 1.1.0

254 dances and gestures for Counter-Strike: Source, 231 of them with music or sound effects, seen in third person.

## Changes

- 79 new dances with music, numbers 176 to 254. The numbers of the others do not change.
- After a dance the player looks again where he was looking when it started. `sm_emotes_restore_view 0` turns it off.
- Changing from one dance to another no longer turns the player.
- The model file is now `umbrella_emotes_v110.mdl`, so players who have the one of 1.0.0 download the new one.

## Install

Extract `umbrella-emotes-1.1.0.zip` into the `cstrike/` folder and change map with the server empty.

If the server uses a FastDL, upload the content of `umbrella-emotes-1.1.0-fastdl.zip` to it, also when updating: without the new model players do not see the dances. Players download about 90 MB the first time, or only the new files if they already have 1.0.0.

When updating from 1.0.0 the config is kept. `umbrella_emotes.mdl`, `.vvd` and `.dx90.vtx` in `models/umbrella_emotes/` are no longer used and can be deleted.

## Notes

- Requires SourceMod 1.12 or newer. Counter-Strike: Source only.
- Built against SourceMod 1.12.0-git7265.
- The new dances come from [[ActMod] ounii's Fortnite Emote Pack](https://steamcommunity.com/sharedfiles/filedetails/?id=3798138855) by ounii, with permission of the author. The music and the dances belong to Epic Games.

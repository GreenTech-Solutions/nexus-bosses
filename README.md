> Players: the description, downloads and discussion are on the [mod portal page](https://mods.factorio.com/mod/nexus-bosses).

# Nexus Bosses

Source of the `nexus-bosses` mod: nine summonable bosses on Nexus, the last planet of
[Nexus Extended Promethium Endgame](https://mods.factorio.com/mod/Nexus), for Factorio 2.1 and Space Age.

Required: Nexus, Nexus-Threat (storms, shield stabilizer), Big-Monsters, Toxic_biters, Arachnids_enemy and
Electric_flying_enemies (most bosses are copies of their prototypes, and most precursors come from them), TFMG-music (the music of Nexus and
the vault). Optional: mferrari_lib. razi-protocol is not a dependency, but when it is loaded it runs
`prototypes/init.lua` as the last step of its `data-final-fixes`, so this mod sees the nests razi puts on Nexus.

## Code

| Where | What |
| --- | --- |
| `lib/nb_data.lua` | the stages, the bosses, costs and health, the prototypes of other mods the mod needs |
| `prototypes/` | boss copies, beacons, trophies and the warp key, technologies, Nexus without ordinary enemies |
| `scripts/nb_summon.lua` | one summon from beacon to victory: countdown, precursors, spawn, health bar, trophy |
| `scripts/bosses/<boss>.lua` | the nine bosses the mod spawns itself and their mechanics |
| `scripts/nb_resist.lua` | weak and strong damage types computed from entity prototypes |
| `scripts/nb_telegraph.lua`, `nb_strike.lua` | ground warnings and queued strikes |
| `scripts/nb_spider.lua` | movement and targeting for spider-vehicle bosses |
| `scripts/nb_guards.lua` | precursor guards for wrecks and lairs |
| `scripts/nb_migrate.lua` | migration of saves from earlier mod data |
| `scripts/nb_bm.lua` | Big Monsters' random-event setting, Nexus exclusion and removal of monsters from disallowed surfaces |
| `scripts/nb_spawn.lua`, `nb_records.lua` | placing bosses and precursors and their orders, the entities of the active summon |
| `scripts/nb_progress.lua` | defeated bosses per force, stage research, trophies, the end of the story |
| `scripts/nb_gui.lua`, `nb_codex.lua` | the health bar, the Codex of the signal |
| `scripts/nb_expedition.lua`, `nb_story.lua` | wrecks with logs and the signal detector, the camp and the last stand |
| `scripts/nb_bearing.lua` | direction finders, lairs, pylons of suppression |
| `scripts/nb_storms.lua` | storms of Nexus-Threat wake the ruins that drop charged shards |
| `scripts/nb_vault.lua` | the vault of the builders and its glyph lock |
| `scripts/nb_whisper.lua` | hallucinations |
| `scripts/nb_nexus.lua` | the enemies of Nexus and Big Monsters' list of surfaces |
| `scripts/nb_state.lua`, `nb_interface.lua`, `nb_util.lua` | `storage`, the remote interface, shared helpers |

Console command `/nexus-bosses-abort` (administrators) stops a stuck trial.

## Remote API

Remote interface `nexus-bosses` (`scripts/nb_interface.lua`). Other mods may rely on the three functions below and the
event described here. The other functions are for tests and debugging and may change in any version:
`set_ignore_player_presence`, `set_countdown`, `abort_summon`, `migrate`, `forget_migration`, `get_pending_data`,
`set_tracked_health`, `set_next_colossus`, `find_log`, `resist`, `toggle_detector`, `find_lair`, `set_finder`,
`wake_ruin`, `find_story`, `defeat`, `close_reliquary`, `repair_pylon` and `hallucinate`.

| Call | Since | Returns | Side effects |
| --- | --- | --- | --- |
| `api_version()` | 2.5.0 | `1` | none |
| `get_state()` | 2.0.0 | a table, its field `defeated` is the public part | none: it only reads |
| `open_codex(player_index, boss_id?)` | 2.2.0 | nothing | GUI of that player only, see below |

`get_state().defeated` is `{ [force_name] = { [boss_id] = boolean } }`: the victories of every force over every boss.

- A force that has never beaten a boss may have no entry: read it as nine `false`.
- An entry holds all nine boss ids, each `true` or `false`.
- When two forces merge, the victories of the source force go to the destination and the entry of the source is gone.
- The victories belong to the force, so every player of a force sees the same. The result is the same on every peer.
- The call builds the whole state: call it when a view opens or every few seconds, not every tick.

The other fields of `get_state()` (`summon`, `expedition`, `bearing`, `guards`, `storms`, `story`, `vault`,
`ignore_player_presence`, `storm_weakened`) are for debugging and may change in any version.

The custom event `nexus-bosses-boss-defeated` is raised when a force defeats a boss for the first time:
`script.on_event("nexus-bosses-boss-defeated", handler)`. Its fields are `force_index`, `force_name` and `boss_id`.

- It is raised after the mod has finished with the victory: `get_state().defeated` already holds it. A victory in a fight
  has closed its summon by then, so the handler may light a new beacon.
- Its order with other events of the same tick is not fixed, and neither is the tick: the mod notices a victory up to a
  second after the last part of the boss dies. To learn that a stage opened, listen to `on_research_finished`.
- Since 3.1.0. A repeated victory and a merge of two forces do not raise it.
- Without the mod, or with an older version of it, the event does not exist and `script.on_event` fails on the unknown
  name. Require a version that has it, or check `prototypes.custom_event["nexus-bosses-boss-defeated"]` first.
- Victories from before your mod subscribed do not raise it: read them from `get_state().defeated` in `on_init` and
  `on_configuration_changed`.

`open_codex(player_index, boss_id?)` opens the Codex of the signal for one player on the page of a boss: `boss_id` is
one of the nine ids, `"expedition"` for the page of the expedition, or nil for the first boss. Apart from choosing the force's next Colossus variant when that page opens and none is
chosen yet, it changes no game state. It is not read-only either: it recreates the Codex window of that player and makes it `player.opened`, so the window the
player had opened before gets `on_gui_closed`. Call it on a click of the player, not from a tick. A player that does not
exist or an unknown `boss_id` raises an error before any window changes.

Boss ids, in the order of the circles: `arachnid-queen`, `watcher`, `rogue-spidertron` (Whisper), `twin-maws`,
`colossus`, `plague-hulk` (Chorus), `storm-guardian`, `devourer`, `last-commander` (Convergence). Their names are the
locale keys `nexus-bosses.boss-<id>`. The stage technologies are `nexus-whisper`, `nexus-chorus`, `nexus-convergence`
and `nexus-silence`. `nexus-signal-bearing` researches the bearings.

Compatibility. Until the next major version of the mod:

- the names, arguments and meaning of the public part stay as they are: the three functions, the event
  `nexus-bosses-boss-defeated`, `defeated`, the boss ids, their locale keys and the technology names above.
- new fields of `get_state()` and of the event, new optional arguments and new functions may come in any version: read
  only what you need and ignore the rest.
- a change that breaks the public part comes only with a major version and a new `api_version()`.

Check that the interface and the function exist before the call (`remote.interfaces["nexus-bosses"]`), and wrap the call
in `pcall` if your mod must not stop when the other one changes. Before 2.5.0 there is no `api_version`: read its absence
as version 1.

```lua
local api = remote.interfaces["nexus-bosses"]
if api and api.get_state then
  local ok, state = pcall(remote.call, "nexus-bosses", "get_state")
  local victories = ok and type(state) == "table" and state.defeated and state.defeated[force.name] or {}
  if victories["arachnid-queen"] then
    -- the Arachnid Queen is dead for this force
  end
end
```

## Tests

The FactorioTest runner is in the Factorio mod pack. From the pack directory, point it at this mod with `-m`:

```sh
tools/test/run.sh -m /path/to/nexus-bosses
```

## Checks and releases

Checks, the load test and releases run through [factorio-mod-tools](https://github.com/GreenTech-Solutions/factorio-mod-tools) (`.github/workflows/release.yml`). Run `factorio-mod-check` locally before a pull request. A pull request with a release-triggering commit needs a `changes/<name>.<type>` fragment or the `no-notes` label (details in the factorio-mod-tools README). The release workflow writes the version and `changelog.txt`, so do not edit them by hand.

The portal page is `tools/portal/description.md`. `portal.yml`, started by hand (`gh workflow run portal.yml`), publishes it, then `tools/portal/images.sh` sets the gallery from `tools/portal/images/`.

## Credits

- Karu_Kiruna for Nexus and Nexus-Threat
- MFerrari for Big Monsters and the enemy mods the bosses come from
- oobanooba for TFMG Music
- The authors of the sounds, music and icons are listed with their licenses in [CREDITS.md](CREDITS.md)

## License

GPLv3: [LICENSE](LICENSE).

# Changelog fragments

Add one file per topic to `changes/`, named `<name>.<type>`. Use a lowercase name made of letters, digits and hyphens.
Each non-empty line is one player-facing entry. The release adds the list marker, so do not prefix entries with `-`.

Types map to release sections as follows:

| Type | Release section |
| --- | --- |
| `info` | `Info` |
| `major` | `Major Features` |
| `feature` | `Features` |
| `balance` | `Balancing` |
| `bugfix` | `Bugfixes` |
| `locale` | `Locale` |

Use `info` for what players must do by hand when updating a save. This README is not a fragment and CI skips it.

The release builds the changelog from these fragments, adds the changes of the mod list from `info.json` and removes
the fragments. Do not write mod-list changes in a fragment. A pull request without a player-visible change gets the
`no-notes` label instead of a fragment.

Write for players: plain words, no internal names, no tests or CI, one line per change.

Examples:

```text
changes/route-length.balance
Space routes are 75% as long on Easy.

changes/crash-on-load.bugfix
Fixed a crash on load without Krastorio 2.
```

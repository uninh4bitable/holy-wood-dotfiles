# Migrations

`update.sh` runs each `NNN-short-name.sh` here once, in numeric order, as the user, before it
reinstalls; `~/.local/state/holy-wood/migrations.done` records the ones that ran.

A migration must be idempotent, touch only Holy Wood's own files (`~/.config/holy-wood`,
`~/.config/mugen-shell`, `~/.local/state/holy-wood`), back up anything it rewrites, and exit
non-zero on failure (the update then stops before reinstalling). None exist yet.

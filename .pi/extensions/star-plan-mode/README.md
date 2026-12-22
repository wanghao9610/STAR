# Retired

STAR no longer bundles a plan mode for Pi. To get one, install Pi's own `examples/extensions/plan-mode` or a similar extension.

This placeholder stays because every `execs/update.sh` released before 2026-12-22 stops with an error when this path is missing upstream, before it can replace itself with the new updater. Pi ignores the directory: it has no `index.ts`. If an older updater copied this file into a project, it is safe to delete there.

# Tokenly UI handoff

Start with the [current handoff](PROGRESS.md#current-handoff) for the source map and verified behavior. Follow the [development guide](AGENTS.md) and the [UI acceptance checklist](TASKS.md#ui-enhancement-handoff).

Use the user's next brief to set the scope. The latest design pass covered Overview, Providers, Projects, Activity, and Models. Use the supplied TokenDock archive as a visual reference and implement changes in native SwiftUI and Swift Charts for macOS 14 and later. Keep the existing read-only provider integrations, live quota sources, and SQLite records behind the views.

For a quick local check, use [the standalone build](README.md#build-and-run) and run [the data engine tests](README.md#data-engine-tests). Record the checks you performed in [PROGRESS.md](PROGRESS.md) and push scoped commits to the configured private origin.

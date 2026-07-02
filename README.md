# Hermes iOS

Native Swift iOS client for Hermes Agent.

The app connects to a remote Hermes install over SSH, reads Hermes state through Python-over-stdin RPC scripts, and provides iPhone-first views for sessions, kanban, cron jobs, skills, files, usage, workflows, and terminal access.

## Project

- SwiftUI iOS app
- Citadel / swift-nio-ssh transport
- Vendored SwiftTerm terminal renderer
- Xcode project generated from `project.yml`

## Notes

Build outputs, archives, derived data, and local debug artifacts are intentionally ignored.

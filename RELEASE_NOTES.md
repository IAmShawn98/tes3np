# TES3NP Release Notes

## v0.1.22-alpha — unreleased

Changes since the last public release, v0.1.21-alpha.2.

### New Features

- **Server Map:** Access Drak's interactive Server Map directly from the launcher without signing into Discord. Show or hide the map filters to make more room for the map.
- **Server Status:** See whether the server is online, offline, or being verified directly from the launcher.
- **Server Restarts:** See live restart countdowns based on server announcements, downtime notifications, and a 30-second reboot confirmation banner when the server returns online.
- **Extensions:** Replaced the Macro Manager with an expanded system supporting macros, mods, and launcher add-ons with native settings, custom interfaces, and in-game overlays.
- **Window Customization:** Move and resize Game Chat and Server Map, with positions and sizes saved between sessions.
- **Auto-Maximize:** Automatically maximize bordered game windows when launching saved characters, with an option to disable this behavior in Launcher Settings.

### Improvements

- **Auto Reconnect:** Improved downtime detection so automatic reconnection waits for the server to return online rather than repeatedly attempting to reconnect during a confirmed outage.
- **Session Recovery:** Improved recovery after unexpected game or console closure, with clearer recovery progress and the ability to cancel recovery.
- **Login Progress:** Redesigned the login interface with a horizontal progress bar, larger character portraits, clearer individual login stages, and a visible completion state.
- **Game Chat:** Added automatic recovery when live messages stop updating and a silent periodic refresh that waits until the message composer is empty.
- **Game Updates:** Improved the Discord reaction picker and announcement interactions, including adding the first reaction to a post.
- **Happy Hour and Server Status:** Improved recognition of announcement artwork, including seasonal server status graphics, and coordination between Happy Hour and restart notifications.
- **Manage Characters:** Improved the Character Book layout, spacing, artwork, controls, rendering, and character list importing, exporting, and resetting.
- **Character Settings:** Organized account information, auto-login, and character appearance into dedicated sections.
- **Extensions:** Improved installation, removal, updates, folder access, and support for existing character sessions. Long extension names remain on a single line, with clearer status and action controls.
- **Extension Interfaces:** Added flexible native settings pages, custom action controls, paginated lists, editable action sequences, and responsive layouts that match the launcher theme.
- **Window Management:** Improved window responsiveness and saved layouts. Double-click the Game Chat, Server Map, or Game Updates title to restore its default position.
- **Launcher Settings:** Improved preference saving, reversible display previews, reset behavior, and accessibility at different interface sizes.
- **Launcher Interface:** Refined artwork, typography, information panels, spacing, notifications, and interface scaling. Dialogs now open over a consistent dimmed background, including nested dialogs.
- **Rendering Performance:** Reduced incomplete redraws and visible flickering when opening, closing, minimizing, or restoring launcher windows and dialogs.

### Introducing Character Trainer

An extension for creating reusable custom trainers, developed from AutoFish and expanded beyond fishing.

- Create, name, save, edit, run, stop, and delete individual trainers in the paginated My Trainers library.
- Select a trainer to access its Run, Edit, and Delete controls. Run becomes Stop while that trainer is active.
- Build custom action sequences using separate Run Once At Start and Repeat Until Stopped lists, with drag-and-drop reordering and moving actions between lists.
- Add, edit, duplicate, and remove actions using the native Action List editor, with themed scrolling, a focused-list indicator, and grouped Action Controls.
- Configure keyboard and mouse actions, Quick Keys and page navigation, action delays, and repeating intervals for individual trainers.
- Retain automatic fishing and configurable potion consumption while allowing trainers that do not require fishing.
- Use F8 to toggle repeating actions and F9 to restart the entire trainer.
- View live in-game status, character information, session timers, and extension logs.
- Configure optional automatic client reboots, with session recovery and resumption of trainer actions when the game and server are available.
- Attach trainers to existing character sessions, with configurable hotkeys and per-trainer settings.

### Bug Fixes

- **Launcher Interface:** Fixed visible flickering, partially drawn controls, and background redraw issues when opening, closing, minimizing, or restoring windows.
- **Manage Characters:** Fixed Character Book flickering and dialog backdrops that did not dim the entire launcher.
- **Game Chat:** Fixed cases where chat stopped updating or remained visible when the launcher was hidden.
- **Game Updates:** Fixed issues adding the first reaction to announcements and reopening the reaction picker.
- **Discord:** Fixed account menu and sign-out issues.
- **Launcher Settings:** Fixed a window error when saving settings and clipping or inaccessible controls at smaller window sizes and larger text settings.
- **Expansion Pack:** Fixed official Expansion Pack imports containing seasonal music files.
- **Auto Reconnect:** Fixed recovery handling after unexpected game console closure.

# TES3NP Release Notes

## v0.1.22-alpha — unreleased

Changes since the last public release, v0.1.21-alpha.2.

### New Features

- **Server Map:** Access Drak's interactive Server Map directly from the launcher. Move and resize Game Chat and Server Map, with their layouts saved between sessions. Double-click window titles to restore their default positions.
- **Server Status:** Added live server status, automatic restart countdowns, downtime notifications, and reboot confirmations.
- **Character Trainer:** Retired the Extensions manager in favor of a built-in Trainer library and compiled worker.
- **Auto-Maximize:** Added an option to automatically maximize the game window when launching saved characters.
- **Christmas Theme:** Added an annual Christmas theme to the launcher that will activate during the New Life Festival (Jiubsmas) event.

### Introducing Character Trainer

A native launcher feature built specifically for TES3NP that allows players to create and manage custom character automation routines.

- Create, save, edit, run, stop, and delete custom trainers through an integrated trainer library.
- Build custom action sequences using the Action List editor, with separate startup and repeating actions, drag-and-drop organization, and individual action customization.
- Configure keyboard and mouse actions, Quick Keys, page navigation, action delays, and repeating intervals.
- Customize hotkeys for toggling repeating actions and restarting trainers.
- Monitor trainer activity, character information, session timers, and automatic reboot countdowns through an in-game overlay, with detailed Trainer logs available separately.
- Set the game to restart automatically at your chosen interval, use trainers with characters already logged in, and automatically resume training after crashes or server downtime.

### Improvements

- **Auto Reconnect:** Improved server downtime detection, automatic reconnection, and recovery after unexpected game closure, with clearer recovery notifications and cancellation controls.
- **Auto Login:** Redesigned the login progress UI with a horizontal progress bar, larger character portraits, and clearer login stages.
- **Game Chat:** Added automatic recovery when live messages stop updating and silent periodic refreshes without interrupting message composition.
- **Happy Hour:** Improved announcement recognition and coordination with server restart notifications.
- **Character Management:** Improved the Character Book layout, the organization of character settings, and the ability to import, export, and reset character lists.
- **Trainer Data:** Supported original Trainer settings can be copied into the native library, without deleting original extension files.
- **Launcher Settings:** Improved preference saving, display previews, restoration of default settings, and accessibility.
- **Launcher Interface:** Improved visual consistency, artwork, typography, spacing, interface scaling, and responsiveness throughout the launcher.
- **Character Management:** The character list has been redesigned for readability and to incorporate dynamic/custom character profile avatars. Names that are too long will now scroll when hovered over so you can view the name in full. You can also now click your character's avatar to browse for a custom one and click on your character's name to change it on the fly.
- **Launcher Updates:** The launcher should now serve fresh updates mid-session instead of only during a fresh startup of the launcher.
- **Release Notes:** When updating from an older launcher version, you can now view missed changes from previous releases.
- **Launcher Settings:** Improved the Reset Launcher Data option with a more reliable reset process, a loading screen, and automatic reopening of the launcher.
- **Expansion Pack:** You can now manually locate your existing Expansion Pack installation by browsing for its ESP file.
- **Launcher Interface:** Redesigned the Daedric lettering across the launcher's outside borders for a cleaner look.
- **Game Chat and Server Map:** Improved the appearance of window borders when resizing Game Chat and Server Map.

### Bug Fixes

- **Launcher Interface:** Fixed various flickering and visual display issues throughout the launcher.
- **Game Chat:** Fixed an issue where Game Chat remained visible when the launcher was hidden.
- **Game Updates:** Fixed issues with adding reactions to announcements.
- **Discord:** Fixed issues with the account menu and signing out.
- **Launcher Settings:** Fixed clipped and inaccessible controls at different interface sizes.
- **Expansion Pack:** Fixed compatibility issues with seasonal music files in the official Expansion Pack.
- **Character Portraits:** Fixed High Elf and Wood Elf characters displaying each other's portraits.
- **Character Management:** Fixed an issue where editing your character list could cause saved login details to be lost.
- **Launcher Updates:** Fixed issues that could occur when a launcher update failed or was interrupted.
- **Expansion Pack:** Fixed an issue where the launcher could fail to recognize an already installed Expansion Pack after resetting launcher data.

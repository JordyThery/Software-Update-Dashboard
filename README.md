<p align="center">
  <img src="docs/icon.png" width="128" alt="Software Update Dashboard app icon">
</p>

# Software Update Dashboard

*Which devices are on the update their Blueprint asks for, and why the others aren’t yet.*

[![Latest release](https://img.shields.io/github/v/release/JordyThery/Software-Update-Dashboard?label=release)](https://github.com/JordyThery/Software-Update-Dashboard/releases/latest)
[![Downloads](https://img.shields.io/github/downloads/JordyThery/Software-Update-Dashboard/total)](https://github.com/JordyThery/Software-Update-Dashboard/releases)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-blue)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](LICENSE)

A read-only Mac app that shows, for the devices a Blueprint is scoped to, whether they are on the OS version its software update asks for, and if not, why not.

![Software Update Dashboard in Demo Mode: a Blueprint’s dashboard with its progress, categories, readiness and Blueprint health](docs/screenshot.png)

## Features

- **Tracked Blueprints:** a Blueprint with a software update; its devices are those of the groups it’s scoped to, iPads, iPhones and Macs together, each counted once. Scope changes show in the history. Compare with any group to see which of its devices the Blueprint doesn’t reach.
- **A target per device:** a specific version, the newest release, or the newest minor release of the device’s own major, from Apple’s release data. A release is the target from the day Apple posts it publicly; the Blueprint’s delay only sets the deadline, in the device’s local time. A table per platform and major release on the dashboard. An update start date can be set by hand (Blueprint › Set Update Start…). The deadline is the one Jamf sent, as the Blueprint’s devices report it, also after they have installed; a device that missed it and reports a new time shows that as its next install attempt.
- **Nine categories with a diagnosis** for every device: on target, in progress, other update, failed, not started, no activity, offline, no report, and hardware that can’t run the target. The diagnosis says in plain language what stands in the way, such as a passcode, a download problem or a deadline still to come. A device whose target can’t be determined (for example a beta of a newer major) is shown as “Target unknown” with the reason, and isn’t counted. A device whose update status couldn’t be read is shown as “Status not read” and isn’t counted either; such a refresh is shown with a warning, but isn’t saved in the history and sends no notifications. With several software updates in a Blueprint, each device is measured against the one for its own platform.
- **Blueprint health:** each of the Blueprint’s software update declarations by name, one row per version range, with how many devices report it applied, pending, awaiting sync, failed or invalid, and the most common reason. The device list says when a device is on a version the Blueprint’s update doesn’t cover yet, or hasn’t fetched Jamf’s current declarations.
- **Readiness:** how many devices can’t get an enforced update as they are: iPhones and iPads enrolled with User Enrollment, Macs that aren’t supervised, devices on an OS too old for update declarations, devices without declarative device management, and devices that never reported. Each number opens those devices in the list. Each device counts once, under its most basic reason.
- **Earlier steps:** when Apple posts a newer version during an update, a device still installing the version the Blueprint asked for before is measured against the newer one and its deadline, with the earlier version shown as the step it installs first. On a Mac, only when its deadline matches one the Blueprint’s devices reported.
- **Inspect:** the likely cause for a device, from its inventory, status report and declaration reports, with the Blueprint’s declarations for the device’s own platform. The device detail says when it was inspected, and whether a refresh came after. Where the cause is a known problem, Inspect links to it in Help. Inspect Devices to Check counts as it goes and can be stopped.
- **Help** (Help › Software Update Dashboard Help, ⌘?): how each category is decided, where targets and deadlines come from, what Readiness counts and what Inspect does, and Known Problems, each with a link to Apple’s own page about it.
- **Find a Device** (⇧⌘F): a device by serial number or name in every tracked Blueprint, opened in its Blueprint’s device list. With more than one connection, choose This Connection or All Connections; it starts with what the window shows.
- **Open in Jamf Pro:** a device (from its detail, the device list or Device › Open in Jamf Pro, ⌥⌘O) or the Blueprint, in your browser, read-only. It uses the Jamf Pro web address you add to the connection in Settings › Connections.
- **Device details:** Rapid Security Response, beta program, why the pending update started, failures, FileVault and battery health; all of a device’s status items on request, with a filter and Copy (not saved).
- **Content Caches:** every Mac whose content cache is activated, with its health (OK, Warning or Fault, and why), last contact, cache used against its limit, pressure, bytes served, savings and its main content. The detail shows what the cache’s Blueprint sets against what the Mac reports, its parents, its peers (macOS 27), its alerts and its trend. The Blueprints that set up caches show how many of their Macs are configured, activated and applied; caches no caching Blueprint reaches, including those set up with a configuration profile or by hand, are marked “No caching Blueprint”. A Blueprint’s dashboard shows the content caches in each site of its devices. Read with Refresh All and the automatic refresh, or on the page itself.
- **All Connections:** with two or more connections saved, choose All Connections in the connection picker or the Connection menu to see every organization in one window. The Overview has a section per connection with its own summary line and Blueprint cards, and one line across them all; the sidebar lists each connection’s Blueprints under its name, so two Blueprints with the same name in two organizations stay apart. Each connection is read on its own, up to three at a time: one that can’t be read says why in its own section, with Try Again, while the others carry on. Content Caches has a line per connection with its health counts, which opens to its caching Blueprints, above one table of every cache with a Connection column; Find a Device starts on All Connections. All Connections lasts until you quit the app.
- **History** of every refresh, per tracked Blueprint. A tracked Blueprint renamed in Jamf Pro takes its new name at the next refresh.
- **Unsupported hardware** with a replacement list: the model, how many devices, and the last version it can run.
- **Deadlines per time zone:** the deadline is each device’s local time, and unusual time zones are pointed out. Jamf Pro has no time zone for Macs, so a Mac’s computed deadline is measured in this Mac’s time zone, which the dashboard, the PDF report and the summary name. A downloaded update counts as stuck 4 hours after its deadline, and an install as long after 4 hours; status times are read in the connection’s Jamf Pro server time zone (Jamf Cloud normally uses UTC); when a refresh finds that setting looks wrong, the Blueprint’s dashboard and Settings › Connections say so.
- **Exports:** the device list as CSV, a summary, and a report as PDF of the Blueprint on screen or all tracked Blueprints: what the dashboard shows and the devices to check, from the last refresh. With All Connections, the report is made as one PDF per connection, named after it, so you can send each organization only its own. A combined PDF of every connection is the second choice; its first page warns that it covers several organizations and lists them, so it isn’t sent to one of them by mistake.
- **Automatic refresh** (Settings › Automation): every 1, 4 or 8 hours, every tracked Blueprint one after another, each refresh kept in the history, then the content caches. Connections chooses which ones: the connection in use (with All Connections, every connection in the window), or every connection, also those the window doesn’t show; the menu bar item shows the same. With several connections, a notification names its connection. It can keep the Mac awake while it’s on power, and after a sleep it catches up once.
- **Notifications** per tracked Blueprint (Blueprint › Notifications…): when the share on target reaches or drops below a level you choose, and when devices are newly failed or stuck. Notifications give counts only, never device names; when they’re turned off in System Settings, the Notifications sheet says so.
- **Menu bar and login** (Settings › General): a menu bar item with each tracked Blueprint’s share on target, Refresh All and Open Window, and Open at login.
- **Demo Mode:** sample iPads and Macs in the middle of an update, and content caches in every state with ten days of history, without a Jamf tenant, in two sample organizations, Contoso (Demo) and Contoso Europe (Demo), so All Connections (Demo) can be tried. Blueprint › Demo Situation shows what happens when one connection can’t be read, Apple’s release data can’t be read, the saved list of tracked Blueprints can’t be read, the Jamf Pro server time zone is set wrong, or notifications are turned off in System Settings. In Demo Mode, Open in Jamf Pro shows the page instead of opening it, and notifications are written to the activity log instead of being sent.

![All Connections in Demo Mode: the Overview with a section per organization, and the sidebar listing each organization’s Blueprints under its name](docs/screenshot-all-connections.png)

![Content Caches in Demo Mode: the caches with their health, the caching Blueprint, and one cache’s detail with its trend](docs/screenshot-caches.png)

## Requirements

- macOS 15 or later.
- A Jamf Pro environment reached through the Jamf Platform API: an API integration in Jamf Account with read permissions only (see [Permissions](#permissions)). Jamf School isn’t supported.

## Installation

Download the latest build from [Releases](../../releases), unzip, and move **Software Update Dashboard.app** to your Applications folder. The app is signed with a Developer ID and notarized by Apple. Once a day the app asks GitHub whether a newer version exists; turn this off with **Check for updates daily** in **Settings › Updates**, or check now with **Software Update Dashboard › Check for Updates…**. Settings has four tabs: General (Open at login, the menu bar item), Connections, Automation (automatic refresh, keeping the Mac awake) and Updates.

## Getting started

1. In Jamf Account, create an API integration for the environment of your Jamf Pro, with the read permissions under [Permissions](#permissions).
2. Open **Settings › Connections**, add a connection with **+** and enter the region, environment ID, client ID and client secret. Add the Jamf Pro web address if you want **Open in Jamf Pro** to work, and leave the Jamf Pro server time zone on UTC unless your server uses another one. Click **Test Connection**.
3. Choose **Blueprint › Track a Blueprint…** and pick a Blueprint that has a software update. The app reads its groups and devices and shows the dashboard; **Blueprint › Refresh** (⌘R) reads again.

To look around first, turn on **Demo Mode** in the empty window or the **Connection** menu.

## Read only

Software Update Dashboard never changes anything in Jamf. It sends only GET and HEAD requests (and the sign-in), and asks only for read permissions.

## Network use

- The Jamf Platform API in each connection’s region, for the connections in view (and with automatic refresh set to every connection, for all of them).
- Apple’s release data: SOFA by Mac Admins Open Source (`sofafeed.macadmins.io`) and Apple’s software lookup service (`gdmf.apple.com`).
- GitHub, to check for updates of the app.
- Your browser opens Jamf Pro and Apple’s documentation pages only when you click Open in Jamf Pro or a link in Help; the app itself sends nothing for them.

## Where data is stored

- Connections in the app’s settings; client secrets in the Keychain. The tracked Blueprints, the first public posting dates seen for Apple’s releases, automatic refresh, the menu bar item and the notification choices are in the app’s settings too. If the saved list of tracked Blueprints can’t be read, the app keeps a copy of it and can write that copy to `Unreadable Copies` in its Application Support folder, to show it in Finder.
- The history of each tracked Blueprint in the app’s container, with the deadlines its devices reported: counts for 180 days, full refreshes for 7 days and then the newest of each day. When Apple’s release data can’t be read, a refresh stops and the previous one is kept.
- The content caches of each connection in the app’s container, kept the same way: the trend for 180 days, full readings for 7 days and then the newest of each day.
- When you delete a connection in Settings › Connections, the app asks whether to delete its tracked Blueprints, their history and its content caches on this Mac too. Data left by connections deleted earlier is offered for deletion at the bottom of Settings › Connections. If the notification choices can’t be read, the app keeps a copy of them in its settings and says so in the activity log.
- The activity log (Window › Activity Log) in memory only.

## Building from source

Open `Software Update Dashboard.xcodeproj` in Xcode 27 or later and run (⌘R). The app’s only package dependency is [JTKit](https://github.com/JordyThery/JTKit), the shared package of these apps. Resolving it also downloads Microsoft’s MSAL, which JTKit uses for Intune sign-in and which this app doesn’t link or ship.

## Permissions

The app connects through a Jamf Platform API integration; its permissions are set on the API integration in Jamf Account. It needs read permissions only. Test Connection checks the three required ones; without the optional one, a refresh still runs, and only Blueprint health and the declaration reports in Inspect and Content Caches are left out.

| Permission | Needed for | Endpoint |
|---|---|---|
| Blueprints — Read (`blueprints:read`) | **Required.** Lists Blueprints, their software update and scope | `GET blueprints/v1/blueprints` |
| Device groups — Read (`device-groups:read`) | **Required.** The groups a Blueprint is scoped to and their members | `GET pro/v2/groups`, `GET pro/v2/mobile-device-groups/…` |
| Devices — Read (`devices:read`) | **Required.** Each device’s inventory and update status, and the Macs’ content caches | `GET pro/v1/ddm/…/status-items`, `GET pro/v4/computers-inventory` |
| Declarations reporting — Read (`declarations:read`) | Optional. Blueprint health, and the declaration reports in Inspect and Content Caches | `GET ddm/report/v1/declarations/…/devices`, `GET ddm/report/v1/devices/…/declarations` |

## Credits

Release data from [SOFA](https://sofa.macadmins.io) by Mac Admins Open Source.

## Support

If Software Update Dashboard saves you time, you can [buy me a coffee](https://buymeacoffee.com/jordythery). ☕️

## Disclaimer

This tool is provided as-is, without warranty of any kind. Use it at your own risk. This is a personal project. It is not affiliated with or endorsed by my employer, Jamf or Apple. Issues and pull requests are appreciated. Support is best-effort.

## License

[MIT](LICENSE)

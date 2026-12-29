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

- **Tracked Blueprints:** track a Blueprint with a software update; its devices are those of the groups it’s scoped to, iPhones, iPads and Macs together.
- **A target and a deadline per device**, from the Blueprint’s rule and Apple’s release data, in the device’s local time.
- **Nine categories with a diagnosis** in plain language for every device, from on target to hardware that can’t run the target, with a replacement list for that hardware.
- **Blueprint health and Readiness:** which declarations devices report as applied, pending or failed, and which devices can’t get an enforced update as they are.
- **Inspect:** the likely cause for one device or all devices to check, linked to Known Problems with Apple’s own page.
- **Content Caches:** every Mac with an activated content cache, its health, savings and trend, and the Blueprints that set caches up.
- **All Connections:** every organization in one window, each read on its own, with one PDF report per organization.
- **History, exports and notifications:** the refreshes of each tracked Blueprint kept; CSV, summary and PDF; notifications with counts only.
- **Automatic refresh, menu bar item and Open at login** (Settings › Automation and General).
- **Find a Device** (⇧⌘F) and **Open in Jamf Pro** (⌥⌘O).
- **Demo Mode:** two sample organizations with devices mid-update and content caches in every state, without a tenant.

How each category, target, deadline and health is decided: **Help › Software Update Dashboard Help** (⌘?).

![All Connections in Demo Mode: the Overview with a section per organization, and the sidebar listing each organization’s Blueprints under its name](docs/screenshot-all-connections.png)

![Content Caches in Demo Mode: the caches with their health, the caching Blueprint, and one cache’s detail with its trend](docs/screenshot-caches.png)

## Time zones

A deadline worked out from the Blueprint’s rule is in each device’s local time, and unusual time zones are pointed out. Jamf Pro has no time zone for Macs, so whether a Mac is past its computed deadline is judged in the time zone of the Mac running the app, which the dashboard, the PDF report and the summary name; for a Mac in another time zone it can be a few hours off. Deadlines the devices report are shown in that time zone too. A downloaded update counts as stuck 4 hours after its deadline, and an install as long after 16 hours on a Mac and 4 hours on an iPhone or iPad. Only the deadline of the version the Blueprint asks for now counts.

Status times are read in the connection’s Jamf Pro server time zone, set in **Settings › Connections** (Jamf Cloud normally uses UTC). When a refresh finds that setting looks wrong, the Blueprint’s dashboard and Settings › Connections say so.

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

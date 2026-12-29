# Changelog

## 0.5.2 — 2026-12-29

- Once a Blueprint asks for a newer version, no device counts as past the deadline of the earlier one: only the current deadline counts. The device detail still says which earlier deadline a device missed, Deadline per Time Zone lists every device at its current deadline, and the “newly stuck” notification follows the same rule.
- A device that still has an older version pending is always measured against the version its Blueprint asks for now, also when the app can’t tell which Blueprint sent the older one. The device detail shows it as “Older version pending”, with its own deadline.
- A Mac is pointed out as installing for too long after 16 hours instead of 4, because a Mac that installs at night often reports the new version only the next day. iPhones and iPads keep 4 hours.
- A device that contacts Jamf but hasn’t sent a status report since the update started now says so, instead of “switched off or not synced yet”.
- Clearer diagnoses: “No update offered (check deferrals and compatibility)” for a device that reports “No software updates found”, “Update failed: the device has too little free space”, and “Update failed (the device gave no details)”.
- An old pending version is no longer taken as a device’s target when the device only rewrote its deadline later.
- After a refresh that found no devices, a device opened from Find a Device no longer says that it left the Blueprint’s scope.
- The Overview’s “past the deadline” number always comes from the same refresh as the counts next to it.
- Find a Device also finds devices without a target in a saved refresh, for example after the app starts or when searching all connections.
- After a refresh that found no devices, Find a Device searches the last complete refresh instead.
- Choosing All Connections while Blueprints are still being read for the first time no longer leaves a Blueprint stopped and unread.
- A device running a beta of its target version no longer counts as on target until it installs the release. The history chart marks the first refresh with this change.
- The activity log and its bug report hide more passwords, keys and serial numbers.
- A number in an answer from Jamf Pro or a content cache that is too large to read is treated as missing instead of stopping the app.

## 0.5.1 — 2026-12-18

- Devices whose status couldn’t be read show as “Status not read” and no longer raise the share on target. Such a refresh is marked with a warning, and isn’t saved or notified.
- A refresh that suddenly finds no devices is no longer saved or notified.
- In Blueprints with several software updates, each device is measured against the update for its own platform and OS version.
- A device without a contact date in Jamf Pro is no longer called offline.
- Deleting a connection asks whether to delete its data on this Mac too.
- Inspect results show when the device was inspected, and a renamed Blueprint takes its new name at the next refresh.
- Reports and the dashboard name the time zone they use, the history chart is clearer, and Demo Mode has fixes.

## 0.5.0 — 2026-12-12

- **All Connections:** with two or more connections saved, choose All Connections in the connection picker or the Connection menu to see every organization in one window. The Overview has a section per connection with its summary and Blueprints, and one line across them all; the sidebar lists each connection’s Blueprints under its name. A connection that can’t be read says why in its own section, with Try Again, while the others are read as usual. All Connections lasts until you quit the app.
- **Content Caches** with All Connections shows each connection as one compact line, with its health counts, when it was read and Refresh, that opens to its caching Blueprints. Below it, one table lists every cache with its connection and the same columns as with one connection. The filter now sits next to the cache count, and a Blueprint’s caches by site use only its own connection’s caches.
- **Find a Device** lets you choose between This Connection and All Connections when you have more than one connection. It starts with what the window shows, says what it searches, and names the connection of each match. It also has its own toolbar symbol.
- **Overview:** each Blueprint’s card says in words what its progress bar shows, for example “5 need attention · 3 not updatable”. With All Connections the Overview keeps a readable width.
- **Device list:** a target version limited by the device’s hardware is now written in the normal text color, with a colored warning sign beside it, so it is easier to read.
- **Find a Device and Notifications** now look like the app’s other sheets, with a title and the buttons at the bottom.
- **PDF reports:** with All Connections, the report is made as one PDF per connection, named after it, so each organization gets only its own. A combined PDF is the second choice; its first page warns that it covers several organizations and lists them.
- **Automatic refresh** (Settings › Automation) can refresh the connection in use or every connection, also those the window doesn’t show. The menu bar item shows the same Blueprints, and with several connections a notification names its connection.
- **A sign-in that isn’t accepted** now reads “Sign-in failed: the client ID or secret isn’t accepted.”, with where to change them, the same on the Overview, in Content Caches and on a Blueprint’s page. The server’s full answer is in the activity log.
- **Demo Mode** has a second sample organization, Contoso Europe (Demo), so All Connections (Demo) can be tried, and a new Demo Situation, One Connection Can’t Be Read.

## 0.4.4 — 2026-12-03

- Requests to Jamf and for Apple’s release data identify Software Update Dashboard by name and version, as Jamf recommends.
- When a server answers an error with a web page, the error message no longer shows the page’s code; the activity log still keeps the full answer.

## 0.4.3 — 2026-11-28

- **A first read keeps going** when you leave the Overview or a Blueprint’s page while it runs; Stop Refresh ends it, on the Blueprint’s page or, for all of them, on the Overview. A Blueprint whose read you stopped now says “Refresh Stopped” instead of reporting an error, and isn’t read again until you ask.
- **Stop Tracking during a refresh** stops that refresh first, so the Blueprint’s history is really deleted.
- **Changes made during a refresh** (Set Update Start, Compare with a Group) are read again as soon as that refresh ends, so the dashboard shows them.
- **Renaming a connection** keeps its results on screen; pointing it at another environment reads that environment.
- **Inspect Devices to Check** shows how far it has got (“Inspecting 8 of 120 devices”) and can be stopped; a problem with one Blueprint’s Inspect no longer shows under the devices of the others.
- **Track a Blueprint:** clicking quickly from one Blueprint to the next no longer shows a warning, and the scope is shown correctly when the groups arrive later; a group list that can’t be read is now reported.
- **When the history or the content cache trend can’t be saved** on this Mac, the dashboard, the Content Caches page and the activity log now say so.
- **The PDF report** is made while the window keeps responding, and lists up to 180 devices to check per Blueprint, counting the rest (every device is in the CSV export).
- **The share on target** has up to one decimal in the window too, as in the menu bar, notifications and the summary. It is rounded down, so it reads 100% only when every device is on target, and a share just under a notification level never reads as that level.
- **Wording:** sizes are written as in Finder, with zero as “0 KB”; the beta program setting reads Allowed, Always on or Always off; pressure reads “12%”; live figures sent more often than once a minute are given in seconds; the summary’s unreadable-status line starts with “Warning:”.

## 0.4.2 — 2026-11-27

- **Content Caches:** when a cache’s inventory report is old, its reason now says whether the Mac is still in contact with Jamf Pro, for example “In contact today, but no inventory report for 11 days”, or “No contact for 60 days” when it isn’t. The Warning and Fault levels are the same as before.

## 0.4.1 — 2026-11-27

- **Content Caches:** a cache that a caching Blueprint reaches no longer shows its declaration as not applied, with a Warning, when the declaration is applied. A cache’s serial number, model and macOS version, which were missing, are now shown.

## 0.4.0 — 2026-11-26

- **Content Caches:** a new page in the sidebar lists every Mac whose content cache is activated, with its health (OK, Warning or Fault, and why), last contact, cache used against its limit, pressure, bytes served, savings and main content. Show all caches, those that need attention or those without a caching Blueprint, and sort on any column.
- **A cache’s detail:** what its caching Blueprint sets against what the Mac reports, its parents, its peers on macOS 27, its alerts, and its trend of savings, with a mark where its counters started again. Status Items… shows the Mac’s whole status report.
- **Caching Blueprints:** each Blueprint that sets up content caching shows how many of its Macs are configured, activated and have the declaration applied, and lists the Macs that aren’t caching yet. Caches that no caching Blueprint reaches, including those set up with a configuration profile or by hand, are marked “No caching Blueprint”.
- **Content caches by site** on a Blueprint’s dashboard and in its PDF report: the worst health of the caches in each site of its devices, or that a site has none. Show Caches opens that site’s caches.
- **Refresh All and the automatic refresh** also read the content caches, after the tracked Blueprints. Nothing new to grant: the app uses the same read permissions as before.
- **Help** has a Content Caches section explaining what counts as a cache, how savings are worked out and when a cache gets a Warning or a Fault.
- **Demo Mode** shows content caches in every state, with ten days of history.

## 0.3.4 — 2026-11-25

- **Blueprint health reads much faster** on Blueprints with many devices: the declaration reports are read a few pages at a time, and declarations no device in scope holds any more are read once instead of for every device.
- **A device offline for weeks** whose own copy of a declaration is out of date now shows that it hasn’t fetched Jamf’s current declarations.

## 0.3.3 — 2026-11-25

- **Demo Mode** has two new Demo Situations in the Blueprint menu: Server Time Zone Set Wrong and Notifications Turned Off.
- **Demo Mode’s sample data** also shows Macs that missed the deadline and report their next install attempt, a Mac stuck installing with no contact since, a bootstrap token failure, update files Apple no longer offers, and a pilot device that has left the Blueprint’s scope.
- **Inspect** says “Couldn’t be inspected” when a device’s details can’t be read.

## 0.3.2 — 2026-11-25

- **Deadlines stay Jamf’s.** The deadline Jamf sent is remembered per Blueprint, so it keeps counting after the devices that reported it have installed (“As the Blueprint’s devices reported it earlier”). A deadline a device reports is used whatever install reason the device gives, and a deadline written with a 12-hour clock is now read.
- **Next install attempt.** When a device that missed the deadline reports a new time, it stays past the deadline and the device detail shows that time as its next install attempt.
- **Earlier steps on Macs** are recognized only when the Mac’s deadline matches, to the minute, one the Blueprint’s devices reported; otherwise the Mac’s version is shown as another pending version. iPhones and iPads are unchanged.
- **Clearer diagnoses:** a device that has been installing for hours without contact since (“switched off or stuck”); a Mac that couldn’t get its bootstrap token; update files Apple no longer offers.
- **A device that hasn’t fetched Jamf’s current declarations** is no longer shown as on a version the update doesn’t cover.
- **Readiness** counts each device once, under its most basic reason.
- **The Jamf Pro server time zone:** when it looks wrong, the Blueprint’s dashboard says so, with a button to Settings › Connections, which offers to use UTC.
- **Notifications** give counts only, never device names. When notifications are turned off in System Settings, the Notifications sheet says so right away, with a button to open System Settings, and says when a saved notification will start.
- **Find a Device** says when a device has left the Blueprint’s scope since the refresh it was found in.

## 0.3.1 — 2026-11-14

- **Deadlines stay put when Apple re-dates a release.** When Apple changes the posting date of a release that was already public, the deadline no longer moves to the new date. The app uses the deadline Jamf sent, as the Blueprint’s devices report it, for every device of that Blueprint, including devices that haven’t reported it yet; their deadline says “As the Blueprint’s other devices report it”. Without such reports it counts from the first public posting date it saw. A deadline a device reported before the change is no longer marked as possibly out of date.

## 0.3.0 — 2026-11-10

- **Readiness** on the dashboard: how many devices can’t get an enforced update as they are: iPhones and iPads enrolled with User Enrollment, Macs that aren’t supervised, devices on an OS too old for update declarations (iOS and iPadOS 16 or earlier, macOS 13 or earlier), devices without declarative device management, and devices that never reported. Each number shows those devices in the list.
- **Help** (Help › Software Update Dashboard Help, ⌘?): how each category is decided, where a device’s target and deadline come from, what an earlier step of the Blueprint is, what Readiness counts and what Inspect does. Known Problems describes reasons an update doesn’t install, each with a link to Apple’s own page about it, and Inspect links to the problem it finds.
- **Find a Device** (⇧⌘F, also in the toolbar and the Device menu): a device by serial number or name in every tracked Blueprint, from its last refresh, opened in its Blueprint’s device list.
- **Open in Jamf Pro:** a device’s page (from its detail, the device list’s context menu, or Device › Open in Jamf Pro, ⌥⌘O) or the Blueprint’s page, in your browser. Device pages open read-only, and opening more than 10 devices at once asks first. It uses the Jamf Pro web address you add to the connection in Settings › Connections.
- **Export Report as PDF:** for the Blueprint on screen or all tracked Blueprints, with what the dashboard shows and the devices to check, from each Blueprint’s last refresh.
- **Automatic refresh** in a new Automation tab in Settings: off, or every 1, 4 or 8 hours. Every tracked Blueprint is read one after another and each refresh is kept in its history. The Overview shows the last and next refresh, any problem, and a Stop button while it runs. A refresh that fails keeps the previous one and is tried again at the next interval. It can keep this Mac awake while it’s on power (off by default); after a sleep it catches up once.
- **Open at login** and **Show in menu bar** in Settings › General. The menu bar item shows each tracked Blueprint’s share on target with a colored dot, Refresh All and Open Window.
- **Notifications per tracked Blueprint** (Blueprint › Notifications…): when the share on target reaches or drops below a level you choose, and when devices are newly failed or stuck. Only a change between two refreshes notifies. Permission is asked when you turn a notification on.
- **Refreshing** shows each step as it goes, for example “Reading Blueprint health, 3 of 18 declarations”, and can be stopped; the previous refresh stays.
- **The history** stays small and quick to read with frequent refreshes: counts are kept for 180 days, full refreshes for 7 days and then the newest of each day.
- **Earlier steps of the Blueprint** are recognized in more cases: a device that reports the older version pending with the newer version’s deadline, or the current version with the earlier step’s deadline, is measured against the Blueprint’s current version and deadline, with the earlier step shown. Deadline per Time Zone lists a device at an earlier step’s passed deadline only when it counts as past that deadline, so the dashboard’s number and the table agree.
- **Hardware to Replace** no longer lists a device that runs the newest release of its own major that Apple ships for its model, under a Blueprint for minor updates.
- **A device with update failures since the update started** and nothing in progress now counts as Failed instead of Not started.
- **Clearer diagnoses:** a download declined over a cellular connection (the device needs Wi-Fi), a passcode that has to be entered to install (also while the update downloads), and an OS too old for update declarations.
- **Battery** in Inspect follows Apple’s minimums: low under 20% or with a battery error; under 30% on iPhone and iPad an automatic install may wait for charging.
- **Inspect** no longer lists update errors from before a device on target installed its target.
- **The device detail** shows a pending version the device already runs as “already installed, ignored”.

## 0.2.0 — 2026-11-10

- **Blueprint health:** each of the Blueprint’s software update declarations by name, one row per version range, with how many devices report it applied, pending, awaiting sync, failed or invalid, and the most common reason. Declarations that apply to no device in scope are summed up in one line. The dashboard says how many devices are on a version the Blueprint’s update doesn’t cover yet.
- **Clearer causes in the device list:** a version the Blueprint’s current declarations don’t cover yet; a device that hasn’t fetched Jamf’s current declarations yet, with when it last reported; a failed or invalid update declaration.
- **Inspect** lists the Blueprint’s current declarations for the device’s own platform, each named by its own versions, with how each one stands; the others are summed up in one line. An update error since the update started comes first, unless the device has started downloading or installing since; an offline device is offline first.
- **Device details:** Rapid Security Response, beta program, why the pending update started, the number and time of failures, FileVault and battery health. The useful ones are also in the device list’s CSV.
- **All status items of a device,** read from Jamf Pro when asked, with a filter and Copy. They aren’t saved.
- **An earlier step of the Blueprint** is recognized also after Apple has replaced it in its public catalog, for example 27.2 due November 19 while the Blueprint now asks for 27.2.1: the device is measured against 27.2.1 and its deadline, with 27.2 shown as the step it installs first. Deadline per Time Zone lists a device past such a step’s deadline under that step.
- **A stopped refresh** is never saved in the history.

## 0.1.1 — 2026-11-10

- **When Apple posts a newer version during an update,** a device still installing the Blueprint’s earlier version is measured against the newer one and its deadline, and shown as installing the earlier version first. Once that earlier version’s own deadline has passed and it isn’t installing, the device keeps the newer target but counts as past its deadline, for example “26.7.2 downloaded but not installed after its deadline”. A pending version from a report older than the update’s start no longer affects the target or the deadline.
- **A device that installed but hasn’t reported it yet** counts as on its new version, using the newer of the version it reports and the one in Jamf Pro’s inventory. An install state left over from that install is ignored.
- **An update that has been installing for more than 4 hours** is pointed out when the device checks in with Jamf afterwards without reporting a new status.
- **A downloaded update** is called stuck 4 hours after its deadline, not the moment the deadline passes.
- **Inspect** shows each declaration’s exact version range (for example macOS 26.0 to 26.7.1) and counts only the declarations for the device’s own OS. It says when Jamf’s update didn’t cover the device’s version yet at the device’s last report, and when the device hasn’t fetched a new declaration. A device on target lists no declaration that doesn’t apply. A stuck install comes before an outdated declaration report. An error from before the update started, including one about the bootstrap token, is listed but never given as the likely cause.
- **The diagnosis** says “no error since the update started” when the device has only an older error.
- **Dashboard:**
  - By Major Release shows the Blueprint’s deadline once, with the number of devices that report another one and how many are past their deadline.
  - Deadline per Time Zone shows one row per target and deadline, points out a reported deadline hours off the rest, and explains Macs’ missing time zone once.
  - The history chart shows steps between refreshes, marks when an Apple release moves the targets, and labels its scale as devices.
- **History** no longer marks a change of the Blueprint’s software update when only this Mac’s region or clock format changed. The first refresh after updating is marked as an app update, as targets are now worked out a little differently.
- A target that is the newest a model can run is explained in a help tag and to VoiceOver, not by its color alone.

## 0.1.0 — 2026-11-09

The first release.

- **Track a Blueprint’s software update:** for the devices in the groups a Blueprint is scoped to (iPads, iPhones and Macs), see which are on the OS version the Blueprint asks for, and why the others aren’t yet.
- **A target and a deadline per device,** from the Blueprint and Apple’s release data, in each device’s local time.
- **Every device in a category with a plain-language diagnosis,** and Inspect for the likely cause on a single device.
- **A dashboard per Blueprint:** progress, history, deadlines per time zone and hardware to replace. The device list and a summary can be exported.
- **Read only:** connects to the Jamf Platform API with read permissions only, and never changes anything in Jamf.
- **Demo Mode** with sample iPads and Macs, to try the app without a Jamf tenant.

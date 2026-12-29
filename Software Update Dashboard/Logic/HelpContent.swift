import Foundation

/// One section of Help › Software Update Dashboard Help.
nonisolated struct HelpTopic: Sendable, Hashable, Identifiable {
    var id: String
    var title: String
    /// Each paragraph or list item, in plain words.
    var paragraphs: [String]
}

/// A known reason an update doesn’t install, as Apple’s own documentation
/// describes it, in the app’s own words, with a link to that page.
nonisolated struct KnownProblem: Sendable, Hashable, Identifiable {
    var id: String
    var title: String
    var text: String
    var sourceTitle: String
    var source: URL
}

/// What Help says. Only problems with a public source are listed; every
/// link was opened on 2026-11-10.
nonisolated enum HelpContent {
    static let categories = HelpTopic(id: "categories", title: "How Each Category Is Decided", paragraphs: [
        "Every device is measured against its own target, and the first rule that fits decides its category:",
        "On target: the device runs its target version or a newer one. The newer of the version the device reports and the one in Jamf Pro’s inventory counts, so a device that just installed counts as soon as either shows it. A beta build of the target version itself doesn’t count: the device is on target once the release is installed.",
        "No report: Jamf Pro has no software update status for the device, and it was in contact recently.",
        "Unsupported: no release applies to the device’s hardware, or it can’t run the major release its target belongs to.",
        "Offline: the device hasn’t contacted Jamf Pro for more than 30 days. When Jamf Pro has no contact date for a device, its newest status report counts instead; with neither, it isn’t called offline.",
        "No activity: the device’s last status report is from before the update started, so it says nothing about this update.",
        "Other update: the device is downloading or installing a version below its target, for example an earlier step of this Blueprint.",
        "In progress: the device is downloading, has downloaded or is installing its target.",
        "Failed: the install failed, or the device reported update failures since the update started and isn’t downloading or installing anything now.",
        "Not started: the device reported since the update started, and nothing is pending.",
        "Status not read: the device’s software update status couldn’t be read this time (a server error, a timeout or a refused read), and Jamf Pro’s inventory doesn’t show it on its target. It isn’t measured: it’s left out of the counts and the progress figure. A refresh with such devices is shown with a warning, but isn’t saved in the history and sends no notifications. Refresh again.",
        "Target unknown: the device has no target, so it isn’t measured and isn’t in any count or the history. The reason is shown, for example Apple’s release data couldn’t be read, the Blueprint has no software update for the device’s platform, Apple has no release for it, or the device runs a beta of a newer major release.",
    ])

    static let targets = HelpTopic(id: "targets", title: "Where the Target and the Deadline Come From", paragraphs: [
        "A Blueprint that names a version: that version is the target, by the deadline the Blueprint sets, in each device’s own local time.",
        "Latest: the newest release Apple offers publicly that the device’s model can run, from the day Apple posts it. Minor updates: the newest public release of the device’s own major release. The deadline is Apple’s public posting date plus the Blueprint’s days, at the Blueprint’s time of day, in the device’s local time. When Apple later changes the posting date of a release that was already public, the deadline stays the one Jamf sent, as the Blueprint’s devices report it. The app remembers that deadline per Blueprint, so it keeps counting after those devices have installed, as long as the version is the rule’s target.",
        "What Jamf sent comes first: when a device reports the rule’s version or a newer one pending from a declaration, after the update started, that version is its target, with the deadline the device reports. When it differs from the Blueprint’s rule, the device detail shows both. A pending version older than the one the Blueprint asks for is never the target: the Blueprint’s version and deadline count. For a Blueprint set to Latest or Minor updates, the device detail shows the older version with its own deadline.",
        "A Mac that misses its deadline picks a new time to try again. When it reports a time after the Blueprint’s deadline has passed, that is its next install attempt: the Blueprint’s deadline still counts, so the Mac stays past it, and the device detail shows the time as Next install attempt.",
        "A deadline a device reports is a moment, shown in this Mac’s time. A deadline worked out from the rule is the device’s local time. Macs have no time zone in Jamf Pro, so their computed deadline is each Mac’s own local time. Whether a Mac is past that deadline is judged in the time zone of the Mac running this app, so for a Mac in another time zone it can be a few hours off.",
        "A Blueprint with several software updates: each device is measured against the one for its own platform, and where the updates’ conditions compare OS versions, the one for its version. A device none of them applies to is Target unknown. When several still apply to the same devices, the dashboard says so, and each device is measured against the first.",
        "The device detail says where each target and deadline comes from.",
    ])

    static let earlierStep = HelpTopic(id: "earlier-step", title: "An Earlier Step of the Blueprint", paragraphs: [
        "When Apple posts a newer version while devices are still installing the version the Blueprint asked for before, the device first installs that earlier version: an earlier step of the Blueprint. Its target is the newer version, with the Blueprint’s current deadline. The step is shown in the device detail and isn’t counted against the device.",
        "Jamf’s status reports don’t name the declaration that sent a pending version, so the app recognizes an earlier step by its deadline: the deadline this Blueprint gives that version, or the newer version’s own deadline when Jamf already sent it. A Mac writes its deadline in UTC, so for a Mac the deadline has to be, to the minute, one the Blueprint’s own devices reported for that version while the app was refreshing it; otherwise the device detail shows it as Older version pending, because it may come from another Blueprint.",
        "A device never counts as past the deadline of an earlier step or another older version. Once the Blueprint asks for a newer version, only that version’s deadline counts, for every device. When a device didn’t install the older version by its own deadline, the device detail says so, with that version and deadline.",
    ])

    static let readiness = HelpTopic(id: "readiness", title: "Readiness", paragraphs: [
        "Readiness counts the devices an enforced software update can’t reach as they are. Each number opens those devices in the device list.",
        "OS too old for update declarations: Apple’s update declaration starts at iOS and iPadOS 17 and macOS 14, so an older device can’t receive it. When Apple’s data gives its model a newer version, its diagnosis says so.",
        "No declarative device management: the Blueprint can’t reach these devices.",
        "User Enrollment: iPhones and iPads enrolled this way. Apple allows the enforced update on supervised and device enrollments only.",
        "Macs not supervised: on macOS, Apple allows the enforced update on supervised Macs only.",
        "Never reported: Jamf Pro has no status report of the device at all.",
        "Each device counts once, under the first of these reasons that applies to it, in this order: an iPad on iPadOS 15 without declarative device management counts under OS too old only.",
    ])

    static let inspect = HelpTopic(id: "inspect", title: "Inspect", paragraphs: [
        "Inspect reads a device’s status report and its declaration reports from Jamf again, and lists every reason it may not update, the likely cause first.",
        "Devices to check are those whose diagnosis needs someone to look at it, in any category; Inspect Devices to Check looks at them all. On the dashboard, Needs attention counts the Failed and Not started devices.",
        "An error from before the update started is listed but never given as the likely cause. A device on its target lists no errors from before it installed it.",
        "Where a finding is one of the known problems below, Inspect links to it.",
        "Inspect only reads: it never changes anything in Jamf.",
    ])

    static let caches = HelpTopic(id: "content-caches", title: "Content Caches", paragraphs: [
        "Content Caches lists every Mac whose content cache is activated, as its inventory in Jamf Pro says. They are read together with Refresh All and the automatic refresh, or with Refresh on the Content Caches page. Every Mac’s inventory is read, because Jamf’s list can’t be limited to caches; nothing changes in Jamf.",
        "Caching Blueprints are the Blueprints that send Apple’s content caching declaration. For each one the page shows how many Macs its scope reaches, how many of them have an activated cache and on how many the declaration is applied. A cache that no caching Blueprint reaches is listed under No Caching Blueprint.",
        "Caches set up with a Jamf Pro configuration profile (the Content Caching payload) or by hand on the Mac also show as No Caching Blueprint: the app can’t see which payloads a profile holds, so it can’t tell them from a cache nobody set up.",
        "Saved is what a cache served to devices, to its peers and to the caches below it, minus what it had to fetch from Apple, since its counters started. Bytes held as personal (iCloud) content are shown, never counted as a saving on their own. When a cache’s counters start again, for example after it was turned off and on, the trend marks it and counts on from there.",
        "Fault: the cache is activated but not running, its status or startup status isn’t OK, its registration with Apple failed, every parent cache is unhealthy, or Jamf Pro has no inventory report of the Mac for more than 7 days.",
        "Warning: its registration is pending, its cache pressure reached 50% or more in the last hour, a parent cache is unhealthy, it posted an alert in the last 24 hours, it is moving its data or a move failed, Jamf Pro has no inventory report for more than 48 hours, or its caching Blueprint’s declaration isn’t applied.",
        "How full a cache is never decides its health: a content cache fills up to its limit and then removes the content used least. Pressure shows when it is too small.",
        "The figures come from the Mac’s inventory and are as new as its last inventory report. Macs on macOS 27 also send their status to Jamf Pro when it changes, and their live figures only when the caching Blueprint’s declaration asks for them at an interval.",
        "On a Blueprint’s dashboard, Content Caches by Site shows, for every site of the Blueprint’s devices, the worst health of the caches in that site, or that it has none.",
    ])

    static let topics = [categories, targets, earlierStep, readiness, inspect, caches]

    private static func url(_ text: String) -> URL {
        guard let url = URL(string: text) else { preconditionFailure("Help link: \(text)") }
        return url
    }

    static let problems: [KnownProblem] = [
        KnownProblem(
            id: "bootstrap-token", title: "Bootstrap Token Not Escrowed",
            text: "On a Mac with Apple silicon, the bootstrap token lets the device management service authorize the install of a software update. Without one, the Mac can ask the user for their credentials before it installs an enforced update. The device detail shows the token’s status in Jamf Pro.",
            sourceTitle: "Apple: Use secure token, bootstrap token, and volume ownership in deployments",
            source: url("https://support.apple.com/guide/deployment/use-secure-and-bootstrap-tokens-dep24dbdcf9e/web")),
        KnownProblem(
            id: "network-hosts", title: "Apple’s Software Update Servers Not Reachable",
            text: "Devices download the update catalog and the updates themselves from Apple’s servers, for example gdmf.apple.com, mesu.apple.com, swscan.apple.com and updates.cdn-apple.com. A firewall, proxy or content filter that blocks them makes downloads fail or no update show up. Apple lists every host devices need.",
            sourceTitle: "Apple: Use Apple products on enterprise networks",
            source: url("https://support.apple.com/en-us/101555")),
        KnownProblem(
            id: "passcode", title: "Passcode Needed to Install",
            text: "When an enforced update isn’t installed by its deadline, iPhone and iPad ask for the device’s passcode, if one is set and wasn’t entered earlier. Until someone enters it, the downloaded update waits.",
            sourceTitle: "Apple: Install and enforce software updates for Apple devices",
            source: url("https://support.apple.com/guide/deployment/install-and-enforce-software-updates-depd30715cbb/web")),
        KnownProblem(
            id: "battery", title: "Battery Too Low",
            text: "Apple sets a minimum battery level for installing an update. iPhone and iPad: 20% for an update someone starts, 30% for an automatic one. Mac with Apple silicon: 20% and 50%. Mac with an Intel processor: 50% for both. Apple gives no figure for an enforced update. Downloading and preparing an automatic update needs the device to be connected to power.",
            sourceTitle: "Apple: About software updates for Apple devices",
            source: url("https://support.apple.com/guide/deployment/about-software-updates-depc4c80847a/web")),
        KnownProblem(
            id: "storage", title: "Not Enough Free Space",
            text: "A device needs enough free space to download, prepare and install the update; without it the update can’t install. Free up space on the device.",
            sourceTitle: "Apple: About software updates for Apple devices",
            source: url("https://support.apple.com/guide/deployment/about-software-updates-depc4c80847a/web")),
        KnownProblem(
            id: "enrollment", title: "Enrollment That Doesn’t Allow an Enforced Update",
            text: "Apple’s software update enforcement declaration works on supervised and device enrollments on iPhone and iPad, and on supervised Macs only. It doesn’t apply to iPhones and iPads with User Enrollment, or to Macs that aren’t supervised.",
            sourceTitle: "Apple: software update enforcement declaration (device-management on GitHub)",
            source: url("https://github.com/apple/device-management/blob/release/declarative/declarations/configurations/softwareupdate.enforcement.specific.yaml")),
        KnownProblem(
            id: "offline", title: "Device Offline at the Deadline",
            text: "A device that misses its deadline because it was offline or didn’t meet the requirements notices that it isn’t on the required version, and goes on with the update once it’s connected again.",
            sourceTitle: "Apple: Install and enforce software updates for Apple devices",
            source: url("https://support.apple.com/guide/deployment/install-and-enforce-software-updates-depd30715cbb/web")),
    ]

    static func problem(_ id: String) -> KnownProblem? { problems.first { $0.id == id } }

    /// A clear failure to connect, the only update error that points at
    /// Apple’s servers not being reachable; never a descriptor or asset
    /// error, a bare “download” or “No update found”.
    static let connectionFailure = "not being able to connect to the host|[Cc]ould ?n[o’']t connect|[Cc]annot connect|connection was lost|[Nn]etwork ?[Rr]equired|[Nn]ot connected to the [Ii]nternet|timed out|[Tt]imed ?[Oo]ut|[Hh]ost not found|could not be found"

    /// The known problem an Inspect finding names, if any. `likely`: the
    /// finding is the current likely cause; only then can an update error
    /// point at Apple’s servers (never an earlier error).
    static func problem(forCause cause: String, detail: String, likely: Bool = true) -> KnownProblem? {
        let id: String? = switch cause {
        case "Bootstrap token", "Bootstrap token not escrowed", "Earlier bootstrap token error": "bootstrap-token"
        case "Passcode": "passcode"
        case "Low battery", "Battery under the automatic minimum": "battery"
        case "Low storage": "storage"
        case "User Enrollment", "Not supervised": "enrollment"
        case "Offline": "offline"
        case "Update error", "Earlier update error":
            if detail.range(of: "[Bb]ootstrap ?[Tt]oken", options: .regularExpression) != nil { "bootstrap-token" }
            else if detail.range(of: "Passcode|Keybag", options: .regularExpression) != nil { "passcode" }
            else if detail.range(of: "[Bb]attery", options: .regularExpression) != nil { "battery" }
            else if detail.range(of: "[Dd]isk ?[Ss]pace|[Ll]ow space|free space|[Ss]torage", options: .regularExpression) != nil { "storage" }
            // an update asset Apple no longer has isn’t its servers being unreachable
            else if detail.contains("AssetReloadNotFound") { nil }
            else if likely, cause == "Update error", detail.range(of: connectionFailure, options: .regularExpression) != nil { "network-hosts" }
            else { nil }
        default: nil
        }
        return id.flatMap(problem)
    }
}

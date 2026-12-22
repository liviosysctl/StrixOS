// The power profile (power-profiles-daemon through UPower) as a row, on Power and on the first page
// of Settings.
import QtQuick
import Quickshell.Services.UPower
import Strix

SettingsRow {
    id: root

    readonly property var profiles: PowerProfiles.hasPerformanceProfile
        ? [PowerProfile.PowerSaver, PowerProfile.Balanced, PowerProfile.Performance]
        : [PowerProfile.PowerSaver, PowerProfile.Balanced]
    readonly property bool held: PowerProfiles.degradationReason !== PerformanceDegradationReason.None

    row: "profile"
    title: "Power profile"
    text: root.held ? "Held back: " + PerformanceDegradationReason.toString(PowerProfiles.degradationReason) : ""
    SettingsSegments {
        model: ["Saver", "Balanced", "Performance"].slice(0, root.profiles.length)
        currentIndex: Math.max(0, root.profiles.indexOf(PowerProfiles.profile))
        onActivated: index => PowerProfiles.profile = root.profiles[index]
    }
}

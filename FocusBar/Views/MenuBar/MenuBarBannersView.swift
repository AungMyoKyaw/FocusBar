import SwiftUI

struct IdleTrimBanner: View {
    let awaySeconds: Int
    let onTrim: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let mins = max(1, awaySeconds / 60)
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .foregroundStyle(.orange)
            Text("Away \(mins)m — trim?")
                .font(.caption.weight(.medium))
            Spacer()
            Button("Trim", action: onTrim)
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.mini)
            Button("Keep", action: onDismiss)
                .buttonStyle(.bordered)
                .controlSize(.mini)
        }
        .padding(8)
        .focusCardSurface()
    }
}

struct UpcomingMeetingBanner: View {
    let meeting: UpcomingMeeting
    let onFitDuration: (Int) -> Void

    var body: some View {
        let minsUntil = meeting.minutesUntilStart()
        let fitMinutes = meeting.suggestedFocusMinutes()
        HStack(spacing: 8) {
            Image(systemName: "calendar.badge.clock")
                .font(.caption)
                .foregroundStyle(.blue)
            Text("\(meeting.title) in \(minsUntil)m")
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Spacer()
            if let fitMinutes {
                Button("Fit \(fitMinutes)m") {
                    onFitDuration(fitMinutes)
                }
                .buttonStyle(.borderedProminent)
                .tint(.blue)
                .controlSize(.mini)
            }
        }
        .padding(8)
        .focusCardSurface()
    }
}

struct ReminderCompleteBanner: View {
    let reminder: ReminderItem
    let onComplete: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .foregroundStyle(.green)
            Text("Done \"\(reminder.title)\"?")
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Spacer()
            Button("Complete", action: onComplete)
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .controlSize(.mini)
            Button("No", action: onDismiss)
                .buttonStyle(.bordered)
                .controlSize(.mini)
        }
        .padding(8)
        .focusCardSurface()
    }
}

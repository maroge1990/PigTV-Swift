import PigBase
import SportCore
import SwiftUI

// Audit B2 (Mark, 21 Dec: "Ask first everywhere"): stopping or deleting a recording in progress asks first on every
// device, with the words the Recordings pop-ups already use. Everything else acts at once with the 10 s Undo.

extension View {
    /// "Stop recording X?" for a booking in progress. Answered, it stops at once with no Undo (`ScheduledRules.outcome`).
    package func stopRecordingQuestion(_ asking: Binding<ScheduledRecording?>,
                                       stop: @escaping (ScheduledRecording) -> Void) -> some View {
        confirmationDialog(asking.wrappedValue.map(ScheduledRules.stopQuestion) ?? "", isPresented: Binding(
            get: { asking.wrappedValue != nil }, set: { if !$0 { asking.wrappedValue = nil } }
        ), titleVisibility: .visible, presenting: asking.wrappedValue) { item in
            Button(ScheduledRules.stopConfirm, role: .destructive) { stop(item) }
                .accessibilityIdentifier("scheduled.stop.confirm")
            Button(ScheduledRules.stopKeep, role: .cancel) {}
                .accessibilityIdentifier("scheduled.stop.keep")
        } message: { _ in
            Text(ScheduledRules.stopMessage)
        }
    }

    /// "Stop and delete X?" for a recording still being made (its capture stops and its file goes).
    package func stopAndDeleteQuestion(_ item: Recording, isPresented: Binding<Bool>, delete: @escaping () -> Void) -> some View {
        let tile = RecordedRules.Tile(id: "r:\(item.id)", kind: .single, parts: [item])
        return confirmationDialog(RecordedRules.stopAndDeleteTitle(tile), isPresented: isPresented, titleVisibility: .visible) {
            Button(RecordedRules.stopAndDelete, role: .destructive, action: delete)
                .accessibilityIdentifier("recording.stopAndDelete")
        } message: {
            Text(RecordedRules.stopAndDeleteMessage(tile))
        }
    }

    /// The same question on a page of several recordings: the one asked about, nil when none is.
    package func stopAndDeleteQuestion(_ asking: Binding<Recording?>, delete: @escaping (Recording) -> Void) -> some View {
        func tile(_ item: Recording) -> RecordedRules.Tile { .init(id: "r:\(item.id)", kind: .single, parts: [item]) }
        return confirmationDialog(asking.wrappedValue.map { RecordedRules.stopAndDeleteTitle(tile($0)) } ?? "", isPresented: Binding(
            get: { asking.wrappedValue != nil }, set: { if !$0 { asking.wrappedValue = nil } }
        ), titleVisibility: .visible, presenting: asking.wrappedValue) { item in
            Button(RecordedRules.stopAndDelete, role: .destructive) { delete(item) }
                .accessibilityIdentifier("recording.stopAndDelete")
        } message: { item in
            Text(RecordedRules.stopAndDeleteMessage(tile(item)))
        }
    }
}

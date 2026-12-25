import SwiftUI
import AVKit
import PigBase
import PigState
import PlayerCore
import SportCore

#if os(iOS)
/// The recording player on iPhone and iPad: the picture (an AVPlayerLayer view,
/// so Picture in Picture can be started from here) and PigTV's controls over it (`PadRecordingChrome`: the iPad's card,
/// or the iPhone's slim one). A tap on the picture shows or hides them (`PlayerChromeTimer`); Skip break stays up for the
/// whole break: at the scrub bar's end with the controls, on its own without them.
/// #335: a recording still being made, played more than 30 s short of its live point, offers Go to live (red); for 8 s
/// after the jump "Back to …" sits where Skip break does.
struct RecordingTouchPlayer: View {
    @ObservedObject var model: RecordingPlayerModel
    let close: () -> Void
    @StateObject private var pip = PiPHandle()
    @State private var lastInput = Date()
    /// Codex review of 406: a finger on a control or the scrub bar keeps the controls up (Skip break is in them now).
    @State private var hold = PlayerControlHold()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// 1.10.0 (SPEC-1.10.0): the iPad's recordings card rather than the iPhone's slim one (both `PadRecordingChrome`).
    private var padPlayer: Bool { PadPlayerGate.applies(horizontal: sizeClass, vertical: verticalSizeClass) }
    @State private var padChrome = PadPlayerChromeState()

    var body: some View {
        ZStack {
            NativePlayer(player: model.player, pip: pip, onClosed: close).ignoresSafeArea()
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture {
                    padChrome.tapPicture()
                    lastInput = Date()
                }
                .accessibilityLabel("Video")
                .accessibilityHint("Shows or hides the player controls")
            if padChrome.visible {
                PadRecordingChrome(model: model, pip: pip, slim: !padPlayer, state: $padChrome, close: close,
                                   touch: { lastInput = Date() })
                    .transition(.opacity)
            }
            // With the controls up, the Back to notice (#335) sits above the card and Skip break (#58) is on its bar.
            if !padChrome.visible, model.inBreak != nil || model.goLiveUndo != nil {
                VStack(alignment: .trailing, spacing: PigSpacing.s) {
                    Spacer()
                    if let undo = model.goLiveUndo { undoNotice(undo) }
                    if model.inBreak != nil {
                        Button { lastInput = Date(); model.skipBreak() } label: {
                            Text("Skip break")
                                .font(.headline).padding(.horizontal, PigSpacing.l).frame(minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent).tint(Color.pigAccent)
                        .foregroundStyle(Color.pigOnAccent)
                        .accessibilityIdentifier("recording.skipBreak")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.bottom, PigSpacing.xl)
                .padding(.horizontal, PigSpacing.xl)
                .transition(.opacity)
            }
        }
        .environment(\.playerControlHold, hold)
        .pigAnimation(value: padChrome.visible) // 1.10.0: card, pills and transport fade together (standard, 0.2 s)
        .pigAnimation(value: model.inBreak != nil)
        .pigAnimation(value: model.goLiveUndo)
        // PigTV #628: a recording that ends in its Picture in Picture window closes that too.
        .onReceive(model.$finished) { if $0 { pip.controller?.stopPictureInPicture() } }
        .task(id: lastInput) {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard !UIAccessibility.isVoiceOverRunning else { continue }
                if PlayerChromeTimer.shouldHide(visible: padChrome.visible, lastInput: hold.lastInput(lastInput), now: Date(),
                                                paused: model.paused, panelOpen: padChrome.panelOpen, held: hold.held) {
                    padChrome.hide()
                }
            }
        }
    }

    /// #335: "Jumped to live" and the way back to exactly where the viewer was, for 8 s.
    private func undoNotice(_ undo: RecordingGoLive.Undo) -> some View {
        HStack(spacing: PigSpacing.m) {
            Text(RecordingGoLive.notice).font(.subheadline.weight(.semibold))
            Button { lastInput = Date(); model.undoGoLive() } label: {
                // The Apple TV's white pill (RecordingPlayer.undoPill).
                Label(RecordingGoLive.backLabel(undo), systemImage: "arrow.uturn.backward")
                    .font(.headline).pigFigures().lineLimit(1).fixedSize()
                    .padding(.horizontal, PigSpacing.l).frame(minHeight: 44)
                    .background(Color.white, in: Capsule())
                    .foregroundStyle(.black)
                    .contentShape(Capsule())
            }
            .buttonStyle(PlayerPressStyle())
            .accessibilityIdentifier("recording.goLiveUndo")
        }
        .padding(.leading, PigSpacing.l)
        .background(Color.pigMediaPanel, in: Capsule())
        .foregroundStyle(.white)
    }
}
#endif

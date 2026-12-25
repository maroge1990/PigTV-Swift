"""Puts the old behaviour back into the new code, so that each new test can be seen to fail (trial only)."""
S = "PigKit/Sources/"
R, P, A, C = S + "PlayerUI/RecordingPlayback.swift", S + "PigState/PlaybackModel.swift", S + "PigState/AppModel.swift", S + "PigKit/ContentView.swift"
def edit(path, pairs):
    text = open(path).read()
    for old, new in pairs:
        assert text.count(old) == 1, (path, text.count(old), old)
        text = text.replace(old, new)
    open(path, "w").write(text)
edit(R, [
    ("if let place = startChoice ?? final { continueAt = place }", "if let resumeAt { continueAt = resumeAt }"),
    ("guard hasPlayed, error == nil, player.timeControlStatus == .waitingToPlayAtSpecifiedRate else {", "guard false else {"),
    ("        guard error == nil, let item = player.currentItem else { return }\n        if RecordingResume.reachedEnd", "        guard false, let item = player.currentItem else { return }\n        if RecordingResume.reachedEnd"),
    ("            case .watch(let watch)? where watch.recording == false: break\n", ""),
    ("if playedSeconds >= forgetsRestartsAfter { liveRestarts = 0 }", ""),
])
edit(S + "PigBase/RecordingResume+PigBase.swift", [("return position >= duration - 30", "return false")])
edit(P, [
    ("asksReleaseAgain = old.releaseFailed", "asksReleaseAgain = false"),
    ("            restoreTracks(item: item)\n", ""),
    ("if paused != now { paused = now }", ""),
    ("        guard itemGeneration == item else { return } // the stream is starting again: this was the old one's\n", ""),
    ("        let keepsPicture = reconnecting && PictureInPictureState.shared.active\n", "        let keepsPicture = false\n"),
])
edit(A, [
    ("        if currentPlayback === model { playerPresented = false }\n        Task", "        Task"),
    ("            if !released { self.closedBeforeHandoff = leaving } // PigTV #616: the play made now answers for it first\n", ""),
])
edit(C, [("        reconnecting ? touch : ready\n", "        ready && !reconnecting\n")])
edit(S + "PigState/PlayerAudioSession.swift", [("players.remove(player) != nil, players.isEmpty else", "players.remove(player) != nil else")])
edit(S + "PigState/InterruptionWatch.swift", [("onScreen: onScreen()) { resume() }", "onScreen: onScreen()) { }")])
edit(S + "PigState/PlayerShared+PigState.swift", [("max(0, rewound)", "0")])

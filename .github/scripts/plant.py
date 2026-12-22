"""#444, trial branch only: makes each proven delay certain, in the old tests or the new ones alike. The old tests must fail
with it and the new ones pass. The planted source is never committed. Prints the tests to run."""
from pathlib import Path

T = "PigTVTests/"
SAVE = "Task.detached(priority: .utility) {\n            if let data = try? JSONEncoder().encode(snapshot)"
# file, [any one of these texts], replacement as a function of the text found, how many places, tests to run
PLANTS = [
    (T + "GuideRefreshSwapTests.swift",  # the run crosses a half hour
     ["let window = GuideNavigation.rounded(Date())", "let windowAfter = GuideNavigation.rounded(Date())"],
     lambda s: s.replace("Date()", "Date().addingTimeInterval(1800)"), 1,
     ["GuideRefreshSwapTests/testAFailedRefreshPageLeavesTheOldGuideAndTryAgainFinishesTheSwap"]),
    ("PigKit/Sources/PigState/BrowseModel.swift", [SAVE],  # the low-priority save starts late
     lambda s: s.replace("{\n", "{\n            Thread.sleep(forTimeInterval: 17)\n", 1), 1,
     ["GuideLoadReviewTests/testALateCachedVersionAnswerLeavesAJumpsPendingFirstPageAlone",
      "GuideFirstPageTests/testTheEndStateIsTheOldLoadsEndState"]),
    ("PigKit/Sources/PigBase/PrivateCaches.swift",  # the app store's own prune starts late
     ["            if store.budget.begin() { store.pruneLoop() }"],
     lambda s: "            Thread.sleep(forTimeInterval: 10.5)\n" + s, 1,
     ["CacheTests/testWritesPastTheCapArePrunedWithoutANewStoreAndPrunesAreCoalesced"]),
    (T + "SportFollowTests.swift",  # the first change is slow to go out
     ['async let first: Void = model.addLeague("Football", "League Cup")'],
     lambda s: 'async let first: Void = { @MainActor in try? await Task.sleep(for: .milliseconds(400)); '
               'await model.addLeague("Football", "League Cup") }()', 2,
     ["SportFollowSettingsModelTests/testTwoQuickChangesAreSentInOrderAndTheSecondBuildsOnTheFirst"]),
    (T + "QuickRecordPressReadTests.swift", ["        let polled = await browse.readSchedulesNow()"],  # the poll is slow
     lambda s: "        try await Task.sleep(for: .seconds(3))\n" + s, 1,
     ["QuickRecordPressReadTests/testQuickRecordReadsAgainWhenItsPressReadIsSuperseded"]),
    (T + "RecordPressSupersededReadTests.swift", ["        let polled = await browse.readSchedulesNow()"],
     lambda s: "        try await Task.sleep(for: .seconds(3))\n" + s, 1,
     ["RecordPressSupersededReadTests/testADiscardedPressReadShowingTheCancelIsReadAgainAndNothingIsSent"]),
    (T + "RealPlaybackTests.swift", ["        sport.start()\n"],  # a slow Mac: the play starts 3.5 s late
     lambda s: "        try await Task.sleep(for: .milliseconds(3500))\n" + s, 1,
     ["RealPlaybackTests/testFromTheBeginningNeverWaitsForTheSavedPosition"]),
    (T + "SignInFlowTests.swift",  # the test looks late: only the pairing test waits for "the code is shown" first
     ['        try await eventually("the code is shown") { model.pairing?.code == "ABCD12" }\n        XCTAssertTrue(model.authBusy)'],
     lambda s: "        try await Task.sleep(for: .seconds(8))\n" + s, 1,
     ["SignInFlowTests/testPairingShowsTheCodePollsAndAnApprovalSavesTheTokenAndSignsIn"]),
    (T + "ChannelArtworkTests.swift", ["        try await spin(0.3) // the view's task runs"],  # another page's logo is late
     lambda s: s + "\n        GuidePerf.logoLateHitsForTesting += 1", 1,
     ["ChannelArtworkTests/testALogoAlreadyInMemoryIsDrawnOnTheFirstFrame"]),
    (T + "RecordingDownloadsTests.swift", ["RecordingResume.within(.milliseconds(200))"],  # a slow Mac: 1.5 s more
     lambda s: s.replace("200", "1700"), 3,
     ["RecordingDownloadsTests/testAPositionLookupBehindAHeldSendStillGivesUpAtItsDeadline",
      "RecordingDownloadsTests/testAPositionLookupWithAStalledCancelHandlerStillGivesUpAtItsDeadline",
      # Nothing planted: its second repeat gets the first one's late event.
      "PlaybackLifecycleTests/testPressingTheSyncMarkerTwiceSendsOneEvent"]),
]
for path, texts, change, places, tests in PLANTS:
    source = Path(path).read_text()
    found = [t for t in texts if t in source]
    assert len(found) == 1 and source.count(found[0]) == places, (path, texts, [source.count(t) for t in texts])
    Path(path).write_text(source.replace(found[0], change(found[0])))
    print("\n".join("-only-testing:PigTVTests/" + t for t in tests))

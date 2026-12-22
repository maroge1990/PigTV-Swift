#!/usr/bin/env python3
"""Proves the JourneyRulesTests catch what they are for: breaks one rule each in this checkout's app source (never
committed), then reads the test run and says whether the tests meant to catch each fault failed.

  faults.py plant                    edit the sources (run it in a throwaway checkout only)
  faults.py check tvos|ios <xcresult>...
"""
import json, pathlib, re, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parents[2] / "PigKit/Sources"

# (file, the rule as it is, the rule broken, where: tvos / ios, the tests that must fail)
FAULTS = [
    ("SportEventsSkeleton.swift",
     'if event.hidesResults || hidden {\n                SportSkeletonNote(text: SportFixtureSkeletonRules.tableHidden, identifier: "sport.tennis.draw.hidden")',
     'if event.hidesResults {\n                SportSkeletonNote(text: SportFixtureSkeletonRules.tableHidden, identifier: "sport.tennis.draw.hidden")',
     "tvos", ["testTennisHidesTheDrawWhenSpoilerFree"]),
    ("SportMotorViews.swift",
     "let spoilerFree = SportSpoilers.hidden(preference: model.hidesSpoilers, answer: nil, page: pageHidesSpoilers)\n        // #280: the page's state;",
     "let spoilerFree = false\n        // #280: the page's state;",
     "tvos", ["testF1HidesTheResultsWhenSpoilerFree"]),
    ("SportFixtureSkeleton.swift", "if case .stale(let since) = state {", "if case .stale(let since) = state, Bool(false) {",
     "tvos", ["testAFailedRefreshKeepsTheLeagueWithItsNotice"]),
    ("SportFixtureSkeleton.swift", "if case .emptyStale(let since) = state {", "if case .emptyStale(let since) = state, Bool(false) {",
     "tvos", ["testAFailedRefreshOfAnEmptyLeagueKeepsTheOffSeason"]),
    ("SportMotorViews.swift",
     "if case .stale(let since) = state {\n                    PigStaleNotice(since: since, retry: { await model.load() }, identifier: \"f1.stale\")\n                        .padding(",
     "if case .stale(let since) = state, Bool(false) {\n                    PigStaleNotice(since: since, retry: { await model.load() }, identifier: \"f1.stale\")\n                        .padding(",
     "tvos", ["testAFailedRefreshOfALiveF1WeekendSaysSo"]),
    ("SportPageView.swift", "navigation.leagues[sport] = chosen", "_ = chosen",
     "tvos", ["testMotorsportShowsF1sWeekendThenNASCARsRace", "testEachCricketLeagueShowsItsOwnMatches",
              "testASportPageOpensOnTheLiveFollowsLeagueAndThePillFlipsIt"]),
    ("RecordedRules.swift", "live ? [.watchFromStart, .watchFromLive] : [.resume, .startAgain]",
     "live ? [.watchFromLive, .watchFromStart] : [.startAgain, .resume]",
     "both", ["testAPartlyWatchedCardAsksResumeOrStartAgain|testAPartlyWatchedCardAsksResumeOrStartAgainOnTheIPad"]),
    ("RecordedRules.swift", "tile.isGroup ? .panel : press(tile.lead", "press(tile.lead",
     "tvos", ["testTwoPartsOfOneGameAreOneCardWhosePanelListsThem"]),
    ("ScheduledRules.swift", "case .stop: return confirming ? .stopNow : .ask", "case .stop: return .stopNow",
     "tvos", ["testStoppingARecordingInProgressAsksFirstThenSendsOneCancel"]),
    ("ScheduledRules.swift", 'case .skip: return "\\(item.title) skipped"', 'case .skip: return "\\(item.title) cancelled"',
     "tvos", ["testSkippingATeamBookingActsAtOnceAndUndoBringsItBack"]),
    ("ScheduledRules.swift", "[isRuleBooking(item, rules: rules) ? .skip : .cancel]", "[.skip]",
     "tvos", ["testAOneOffOffersCancelRecording"]),
    ("ScheduledRules.swift", '"Stop recording this series" : "Stop recording \\(rule.match) games"', '"Stop recording this series" : "Stop recording"',
     "tvos", ["testStoppingARuleTakesItsBookingsAndUndoBringsBothBack"]),
    ("DVRModels.swift", ", which was scheduled first.", ".",
     "tvos", ["testABookingThatLosesItsClashSaysSoAndOffersToRecordInstead"]),
    ("SettingsView.swift", "case sport, tvGuide, account, appearance,", "case sport, account, tvGuide, appearance,",
     "tvos", ["testTheMenuListsItsPagesInOrderBesideTheOpenOne"]),
    ("GuideSpeedReadout.swift", "            if on {\n", "            if !on {\n",
     "tvos", ["testTheGuideSpeedReadoutShowsItsLineWhileOn"]),
    ("SettingsSportHomeView.swift", "enabled: model.canEdit && !last,", "enabled: model.canEdit,",
     "tvos", ["testTheLastCompetitionStaysOnUntilAnotherIs"]),
    ("SettingsSportHomeView.swift", '.accessibilityValue(favourite.records ? "Records every game" : "")', '.accessibilityValue("")',
     "tvos", ["testATeamRecordedEveryGameSaysSoAndShowsItsNextRecording", "testRecordAllGamesFlipsAndOffOffersUndo"]),
    ("SettingsSportHome.swift", '"Unfollowed \\(name)"', '"\\(name)"',
     "tvos", ["testFavouriteOffUnfollowsAtOnceAndUndoBringsItBack"]),
    ("ContentView.swift", "RetryCountdown.text(RetryCountdown.remaining(from: started, now: context.date))",
     "RetryCountdown.text(RetryCountdown.remaining(from: started, now: started))",
     "tvos", ["testOfflineCountsDownAndADifferentServerOpensSignInAtTheServer"]),
    ("SignInView.swift", "model.cancelPairing()\n                go(.server)\n            }\n            .disabled(", "model.cancelPairing()\n            }\n            .disabled(",
     "tvos", ["testAKnownServerOffersTheTwoTilesAndChangeGoesBackToTheServer"]),
    ("GuideTVCardRules.swift", "live ? [.watchLive] : []", "[.watchLive]",
     "tvos", ["testALaterProgrammesCardHasRecordAndChannelCentredInOneRow"]),
    ("RecordPage.swift", 'live?.status == "recording" ? "Stop recording" : "Cancel recording"', '"Cancel recording"',
     "tvos", ["testARecordingUnderWayOffersStopRecording"]),
    ("RecordPage.swift", 'static func canChangeStartEarly(_ schedule: ScheduledRecording) -> Bool { schedule.status != "recording" }',
     "static func canChangeStartEarly(_ schedule: ScheduledRecording) -> Bool { true }",
     "tvos", ["testExtraTimeLocksStartEarlyOnceItRecords"]),
    ("RecordPage.swift", 'if gone { return "Ended" }', 'if gone { return "Set to record" }',
     "tvos", ["testSetToRecordSaysSoWhenItsScheduleIsGone"]),
    ("SportHomeRules.swift", "row.filter { $0.followed == true } + row.filter { $0.followed != true }",
     "row.filter { $0.followed != true } + row.filter { $0.followed == true }",
     "tvos", ["testTheHomeIsItsColumnsOnOneScreen"]),
    ("SportHomeRules.swift", "($0.started_at ?? 0, $0.id) > ($1.started_at ?? 0, $1.id)", "($0.started_at ?? 0, $0.id) < ($1.started_at ?? 0, $1.id)",
     "tvos", ["testCatchUpShowsTheRecordingsNewestFirst"]),
    ("SportHomePage.swift", '.accessibilityLabel("\\(column.title), \\(count)")', ".accessibilityLabel(column.title)",
     "tvos", ["testAllLiveGamesOpensItsList"]),
    ("SportScheduleViews.swift", 'Text([range, zone].compactMap { $0 }.joined(separator: " · "))', 'Text([range].compactMap { $0 }.joined(separator: " · "))',
     "tvos", ["testUpcomingHasItsRangeFiltersAndOneRowForTheWeekend"]),
    ("SportFrontPadPage.swift", ".padding(.top, frame.minY)", ".padding(.top, frame.minY + 10)",
     "ios", ["testTheIPadsTabsHaveThePigOnTheTabLineAndNoHeaderRow"]),
    ("GuidePadViews.swift", "y: CGFloat(layout.listOrigin.y))", "y: CGFloat(layout.listOrigin.y) - 40)",
     "ios", ["testTheIPadsCategoryListOpensUnderItsButton"]),
    ("RecordingsPad.swift", "            if item.playLabel != nil {\n                Button(action: watch) {",
     "            if Bool(true) {\n                Button(action: watch) {",
     "ios", ["testARecordingBeingMadeOpensItsCardWithDeleteAndNoWatch"]),
    ("SportPhoneModels.swift", 'hidden ? "Scores hidden" : "Scores shown"', '"Scores shown"',
     "ios", ["testEachLeaguePageHidesItsScoresWhenSpoilerFree"]),
    # Rules one area owns and another area's page shows.
    ("RecordPage.swift", "let airings = (channels.isEmpty ? offered.best.map { [$0] } ?? [] : channels).map { channel in",
     "let airings = (channels.first.map { [$0] } ?? offered.best.map { [$0] } ?? []).map { channel in",
     "tvos", ["testAPressOnAGameToComeOpensRecord", "testAGameOpensItsQualityListAndTheChoiceShowsOnItsRow"]),
    ("SportsGameModels.swift", 'return "Clashes with \\(titles.joined(separator: ", "))"', "return nil",
     "tvos", ["testACardSaysItsRecordingAndTheClash"]),
    ("SettingsSportHome.swift", '"Stopped recording \\(name) games"', '"\\(name)"',
     "tvos", ["testRecordAllGamesOffTakesTheRingAndUndoBringsItBack"]),
    ("ScheduledRules.swift", "hidden.contains(key(rule: rule)) || hidden.contains(key(stoppedRule: rule)) else",
     "hidden.contains(key(stoppedRule: rule)) else",
     "tvos", ["testRecordAllGamesOffInSettingsTakesItsBookingOffScheduledAndUndoBringsItBack"]),
    # A view that lives in one area and is used on another's screens (the area picker's weak spot).
    ("DetailComponents.swift",
     "        self.padding(.horizontal, PigSpacing.xs).padding(.vertical, PigSpacing.xxs)\n",
     "        self.padding(.horizontal, PigSpacing.xs).padding(.vertical, PigSpacing.xxs).disabled(true)\n",
     "tvos", ["testUsernameAndPasswordOpensItsFields"]),
    ("SportSkeletonViews.swift", "Text(status.text).font(SportSkeletonType.status)", 'Text("").font(SportSkeletonType.status)',
     "tvos", ["testUFCShowsTheMainCardAndThePrelims"]),
]


def source(name, old):
    """The file holding the rule: X.swift, or one of the X+Area.swift files the split made of it."""
    stem = name.removesuffix(".swift")
    paths = [p for p in sorted(ROOT.rglob("*.swift")) if p.name == name or p.name.startswith(stem + "+")]
    return [(p, n) for p in paths if (n := p.read_text().count(old))]


def plant():
    wrong = 0
    for name, old, new, *_ in FAULTS:
        places = source(name, old)
        if [n for _, n in places] != [1]:
            print(f"FAULT NOT PLANTED ({sum(n for _, n in places)} places) {name}: {old[:90]!r}")
            wrong += 1
            continue
        path = places[0][0]
        text = path.read_text()
        print(f"{path.relative_to(ROOT).parts[0]}\t{path.name}")
        path.write_text(text.replace(old, new))
    print(f"{len(FAULTS) - wrong} of {len(FAULTS)} faults planted")
    return wrong


def results(bundle):
    data = json.loads(subprocess.check_output(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle]))
    found = {}

    def visit(node):
        if node.get("nodeType") == "Test Case":
            words = []

            def gather(n):
                if n.get("nodeType") == "Failure Message":
                    words.append(n.get("name", "").split("\n")[0][:200])
                for child in n.get("children", []):
                    gather(child)
            gather(node)
            found.setdefault(node["name"].removesuffix("()"), []).append((node.get("result"), words))
        else:
            for child in node.get("children", []):
                visit(child)
    for node in data.get("testNodes", []):
        visit(node)
    return found


def check(where, bundles):
    found = {}
    for bundle in bundles:
        for name, runs in results(bundle).items():
            found.setdefault(name, []).extend(runs)
    missed = 0
    for name, old, _, place, tests in FAULTS:
        if place not in (where, "both"):
            continue
        for test in tests:
            runs = [r for one in test.split("|") for r in found.get(one, [])]
            # A page that never opened says nothing about the rule: a failure on its arrival is not a catch.
            failed = [words for result, words in runs
                      if result == "Failed" and not re.match(r"failed - (recorded|scheduled|recurring) did not open", (words or [""])[0])]
            print(f"{'CAUGHT' if failed else 'MISSED'}\t{name}\t{test}\t{(failed[0] or [''])[0] if failed else [r for r, _ in runs]}")
            missed += not failed
    expected = {one for *_, tests in FAULTS for test in tests for one in test.split("|")}
    for name, runs in sorted(found.items()):
        if name not in expected and any(result == "Failed" for result, _ in runs):
            print(f"ALSO FAILED\t{name}\t{[w[:1] for r, w in runs if r == 'Failed']}")
    return missed


if __name__ == "__main__":
    sys.exit(1 if (plant() if sys.argv[1] == "plant" else check(sys.argv[2], sys.argv[3:])) else 0)

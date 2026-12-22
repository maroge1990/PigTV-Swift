#!/usr/bin/env python3
"""Proves each Apple TV journey (PigTVUITests/*JourneysUITests.swift) catches the fault it is kept for: breaks one focus or
remote rule per journey in this checkout's app source (never committed), then checks that the journey failed on that rule,
not on something else on the way.

  journey-faults.py plant             edit the sources (run it in a throwaway checkout only)
  journey-faults.py check <xcresult>
"""
import re, sys
from faults import ROOT, results

# (journey, test, area folder/file, the rule as it is, the rule broken, how many places, what its failure says)
FAULTS = [
    ("TV1", "testTheRemoteMovesThroughTheGrid", "GuideCore/GuideGridMath.swift",
     "min(max(0, x), maximumOffsetX(duration: duration, metrics: m))",
     "min(max(0, x), maximumOffsetX(duration: min(duration, 20 * 3600), metrics: m))", 1, "stops before the next day|stalled near the end|left the row"),
    ("TV2", "testTheDayStripAndTheWaysBackToNow", "GuideUI/GuideView.swift",
     ".onPlayPauseCommand { backToNow() }", ".onPlayPauseCommand { }", 1, "Play/Pause did not come back to now"),
    ("TV3", "testAProgrammesCardAndHoldMenuGiveTheFocusBack", "GuideUI/GuideView.swift",
     "if idle, usesGridView, !app.hasPlayback {", "if idle, usesGridView, !app.hasPlayback, Bool(false) {", 1, "the focus did not come back"),
    ("TV6", "testTheCategoryList", "GuideUI/GuideCategories.swift",
     "chosen.flatMap { id in chips.contains { $0.id == id } ? id : nil } ?? chips.first?.id", "chips.first?.id", 3, "they opened on"),
    ("TV7", "testEditCategories", "GuideUI/GuideCategories.swift",
     "if let save { model.setShownOrder(save) }", "_ = save", 1, "the move did not land"),
    ("TV8", "testHoldWatchedSelectSeveralAndDelete", "RecordingsUI/RecordedPage.swift",
     "let target = RecordedRules.focusAfterRemoval(order: old, removed: removed, focused: id)",
     "let target: String? = nil", 1, "not on the next card"),
    ("TV9", "testMenuGoesBackToTheCardAndACancelledBookingMovesOn", "RecordingsUI/ScheduledSection.swift",
     "let target = ScheduledRules.focusAfterRemoval(order: order, removed: removed, focused: from)",
     "let target: String? = nil", 2, "the focus is on .*, not scheduled"),
    ("TV11", "testTheHomeItsLiveListAndRecording", "SportUI/SportHomePage.swift",
     ".contextMenu { SportCardMenu(flow: flow, game: game) }", "", 2, "a hold recorded|the menu's Record"),
    ("TV12", "testATopShelfLinkFromAnotherTabFocusesItsCard", "SportUI/SportHomePage.swift",
     "Task { focus = SportHomeRules.cardID(column, id) }", "_ = column", 1, "not on the linked card"),
    ("TV12", "testATopShelfLinkOpensAllLiveGamesOnItsGame", "SportUI/SportHomePage.swift",
     "            arrival = id\n", "            arrival = nil\n", 1, "the focus is not on the game"),
    ("TV13", "testUpcomingRecordsOverItselfAndTheWeekendOpensItsSessions", "SportUI/SportScheduleViews.swift",
     "row.sessions.first?.id", "row.sessions.last?.id", 2, "not on the first session"),
    ("TV16", "testTheMenuItsPagesAndSignOut", "SettingsUI/SettingsView.swift",
     "focus = open ? .stay : .signOut", "focus = .signOut", 1, "not on Stay signed in"),
    ("TV17", "testTheSportPopUps", "SportUI/SettingsSportHomeView.swift",
     ".favourite)\n        .task {", ".record)\n        .task {", 1, "not on Favourite"),
]


def plant():
    for journey, _, name, old, new, times, _ in FAULTS:
        path = ROOT / name
        text = path.read_text()
        if text.count(old) != times:
            sys.exit(f"{journey}: {name} has the rule {text.count(old)} times, not {times}")
        path.write_text(text.replace(old, new))
        print(f"planted {journey}: {name}")


def check(bundle):
    found, missed = results(bundle), 0
    for journey, test, name, *_, says in FAULTS:
        words = [w for result, messages in found.get(test, []) if result == "Failed" for w in messages]
        caught = any(re.search(says, w) for w in words)
        missed += not caught
        print(f"{'CAUGHT' if caught else 'MISSED'}\t{journey}\t{name}\t{words[:1] or [r for r, _ in found.get(test, [])]}")
    return missed


if __name__ == "__main__":
    sys.exit(plant() or 0 if sys.argv[1] == "plant" else (1 if check(sys.argv[2]) else 0))

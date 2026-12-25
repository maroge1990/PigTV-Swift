# Puts the behaviour before #618 to #620 back, keeping the new names, so the new tests must fail.
R = 'PigKit/Sources/RecordingsCore/RecordingsData.swift'
def ed(p, prs):
    s = open(p).read()
    for a, b in prs:
        assert s.count(a) == 1, (p, s.count(a), a[:80])
        s = s.replace(a, b)
    open(p, 'w').write(s)
ed(R, [
    ('        if !ownsSlot, mutationBusy, !waits() {\n            await waitForMutation()\n', '        if !ownsSlot, mutationBusy, !waits() {\n            return false\n'),
    ('            if mutationBusy, !cancellingEarlier(request, airing: airing, exceptHeld: true) {\n                await waitForMutation()\n', '            if mutationBusy, !cancellingEarlier(request, airing: airing, exceptHeld: true) {\n                return false\n'),
    ('        guard !isFixture, !isRetired, !signingOut else { return false }\n        do { return try await statusOnServer(.recording', '        guard false else { return false }\n        do { return try await statusOnServer(.recording'),
    ('if gone, removalSaid', 'if false, gone, removalSaid'),
    ('guard gone || askedAt.timeIntervalSince(at) >= 2 * wait else { continue }', '_ = wait'),
    ('let scheduled = Task { await self.fetchSchedules() }\n        let filesFailure = await files.value', 'let filesFailure = await files.value\n        let scheduled = Task { if let filesFailure { return filesFailure as Error? }; return await self.fetchSchedules() }'),
    ('        let sends = items.map { item in Task { await self.sendWatched(item, to: watched) } }\n', '        for item in items { await toggleWatched(item, to: watched) }\n        let sends: [Task<Date?, Never>] = []\n'),
    ('RecordingResume.within(watchBudget)', 'RecordingResume.within(nil)'),
])
ed('PigKit/Sources/PigBase/AppPresenter.swift', [('guard !refusing, !notices.contains', 'guard false, !refusing, !notices.contains')])
ed('PigKit/Sources/RecordingsUI/RecordedMatches.swift', [('if let kept = entries[item.id], kept.item == item { return', 'if let kept = entries[item.id], kept.item == item, worked < 0 { return')])

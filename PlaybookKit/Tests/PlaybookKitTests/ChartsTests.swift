import XCTest
@testable import PlaybookKit

final class ChartsTests: XCTestCase {
    private func series(_ closes: [Double], start: Int = 1, vol: Double = 100) -> BarSeries {
        let d = closes.indices.map { String(format: "2026-03-%02d", start + $0) }
        return BarSeries(d: d, o: closes, h: closes.map { $0 + 1 }, l: closes.map { $0 - 1 }, c: closes, v: closes.map { _ in vol })
    }

    func testIndicatorsMatchWeb() {
        let v: [Double] = [1, 2, 3, 4, 5]
        XCTAssertEqual(Indicators.sma(v, 3), [nil, nil, 2, 3, 4])
        let e = Indicators.ema(v, 3)
        XCTAssertNil(e[1])
        XCTAssertEqual(e[2]!, 2.25, accuracy: 1e-9) // 1 → 1.5 → 2.25
        let r = Indicators.rsi(v, 2)
        XCTAssertNil(r[1])
        XCTAssertEqual(r[2]!, 100, accuracy: 1e-3, "only gains")
        XCTAssertEqual(Indicators.bollinger(v, 5)[4]!.m, 3)
        XCTAssertEqual(Indicators.macd(Array(repeating: 10, count: 40)).hist.last!!, 0, accuracy: 1e-9)
        XCTAssertEqual(Indicators.anchorIndex(["2026-01-02", "2026-01-05"], "2026-01-04"), 0)
        XCTAssertEqual(Indicators.anchorIndex(["2026-01-02"], "2025-12-31"), -1)
    }

    func testBuildIndexChainsReturnsOnSharedDates() {
        let def = IndexDef(id: "ix", name: "Pair", members: [IndexMember(t: "aaa"), IndexMember(t: "BBB"), IndexMember(t: "ZZZ")])
        let a = series([10, 11, 12, 13, 14])
        // BBB starts a day later, so the index runs on the 4 shared dates.
        let b = series([20, 20, 20, 20], start: 2)
        let built = IndexEngine.build(def, series: ["AAA": a, "BBB": b])!
        XCTAssertEqual(built.tickers, ["AAA", "BBB"])
        XCTAssertEqual(built.missing, ["ZZZ"])
        XCTAssertEqual(built.bars.count, 3)
        XCTAssertEqual(built.bars.first!.d, "2026-03-03")
        // Equal weight: AAA +9.09%, BBB flat → 100 * (1 + 0.0909/2)
        XCTAssertEqual(built.bars.first!.c, 100 * (1 + (12.0 / 11 - 1) / 2), accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(built.bars.first!.h, built.bars.first!.c)
        XCTAssertNil(IndexEngine.build(IndexDef(name: "x", members: []), series: [:]))
    }

    func testWeeklyRollup() {
        let bars = ["2026-03-02", "2026-03-03", "2026-03-09"].enumerated().map { i, d in
            IndexBar(d: d, o: Double(i), h: Double(10 + i), l: Double(i), c: Double(i), v: 1, dv: 1)
        }
        let w = IndexEngine.weekly(bars)
        XCTAssertEqual(w.count, 2)
        XCTAssertEqual(w[0].d, "2026-03-03")
        XCTAssertEqual(w[0].h, 11)
        XCTAssertEqual(w[0].v, 2)
    }

    func testSettingsNormaliseAndRoundTrip() throws {
        let raw: JSONValue = .object([
            "range": "5Y", "tf": "W", "chartId": "gone",
            "inds": .object(["sma1": .object(["on": false, "p": 900])]),
            "anchors": .object(["ix": .array(["2026-01-01", "bad", "2026-01-01", "2026-02-01", "2026-03-01", "2026-04-01"])]),
        ])
        let s = ChartSettings(json: raw)
        XCTAssertEqual(s.range, "6M")
        XCTAssertEqual(s.tf, .W)
        XCTAssertEqual(s.indicator("sma1"), IndicatorSetting(on: false, p: 400))
        XCTAssertTrue(s.indicator("rsi").on)
        XCTAssertEqual(s.anchors["ix"], ["2026-01-01", "2026-02-01", "2026-03-01"])

        var l = Ledger()
        l.indices = [IndexDef(id: "ix", name: "Mine", weighting: .dollar, members: [IndexMember(t: "SPY", w: "")])]
        l.chartSettings = s
        XCTAssertNil(l.chartSettings.chartId, "a dangling chartId is pruned")
        XCTAssertEqual(l.chartSettings.anchors["ix"]?.count, 3)
        XCTAssertEqual(l.indices.first?.weighting, .dollar)
    }

    func testSupportResistance() {
        var l = Ledger(raw: ["reviews": .object(["2026-03-02": .object(["grade": "B"])])])
        l.setSr(date: "2026-03-02", key: "ix:a", side: .support, price: 99.456)
        l.setSr(date: "2026-03-03", key: "ix:a", side: .resistance, price: 105)
        XCTAssertEqual(l.sr(date: "2026-03-02", key: "ix:a").support, 99.46)
        XCTAssertEqual(l.reviews["2026-03-02"]?.grade, "B", "the day's log is kept")
        XCTAssertEqual(l.srHistory(key: "ix:a").map(\.date), ["2026-03-03", "2026-03-02"])
        l.setSr(date: "2026-03-03", key: "ix:a", side: .resistance, price: nil)
        XCTAssertEqual(l.srHistory(key: "ix:a").count, 1)

        let bar = IndexBar(d: "x", o: 10, h: 12, l: 8, c: 11, v: 1, dv: 1)
        XCTAssertEqual(Levels.side(for: 13, bar: bar), .resistance)
        XCTAssertEqual(Levels.side(for: 8.5, bar: bar), .support)
        XCTAssertEqual(Levels.snap(11.9, bars: [bar], tolerance: 0.5), 12)
        XCTAssertEqual(Levels.snap(10, bars: [bar], tolerance: 0.5), 10)
    }
}

final class ReviewTests: XCTestCase {
    private func ledger() -> Ledger {
        var l = Ledger()
        var pb = Playbook.new(type: .stocks)
        pb.raw["id"] = "pb1"
        pb.entryChecklist = ["Wait for the trigger", "Size to 1R"]
        pb.checklist = ["Size to 1R", "No adds"]
        l.playbooks = [pb]
        l.trades = [
            Trade(raw: ["id": "t1", "pbId": "pb1", "ticker": "NVDA", "status": "closed", "entry": "2026-03-03", "exit": "2026-03-09", "stop": "$100", "contracts": "2", "matched": "no", "mistake": "Moved the stop", "lesson": "Leave it"]),
            Trade(raw: ["id": "t2", "pbId": "pb1", "ticker": "AMD", "status": "closed", "entry": "2026-03-01", "exit": "2026-03-02"]),
            Trade(raw: ["id": "t3", "status": "open", "entry": "2026-03-05"]),
        ]
        return l
    }

    func testRulesWhysAndCost() {
        let l = ledger()
        let groups = ReviewLogic.ruleGroups(l.playbooks.first)
        XCTAssertEqual(groups.map(\.label), ["Entry", "Learned from past reviews"])
        XCTAssertEqual(groups.last?.rules, ["No adds"], "duplicates are dropped")
        XCTAssertEqual(ReviewLogic.whyQuestion(["Because I widened the stop.", ""], 1), "Why: I widened the stop?")
        XCTAssertTrue(ReviewLogic.whyLocked(["", ""], 1))
        XCTAssertEqual(ReviewLogic.rootCause(["a", "b", "", "", ""]), "b")
        XCTAssertEqual(ReviewLogic.mistakeCost(stop: 100, pinnedCloses: [98, 95], multiplier: 200), -1000)
        XCTAssertEqual(ReviewLogic.mistakeCost(stop: 100, pinnedCloses: [101], multiplier: 1), 0)
        XCTAssertEqual(ReviewLogic.parseNum("$1,250.5 risk"), 1250.5)
        let dates = ["2026-03-02", "2026-03-03", "2026-03-04", "2026-03-05", "2026-03-06", "2026-03-09", "2026-03-10"]
        let w = ReviewLogic.window(dates, entry: "2026-03-03", exit: "2026-03-08", pad: 1)
        XCTAssertEqual(w.from, "2026-03-02")
        XCTAssertEqual(w.to, "2026-03-09")
    }

    func testSaveReviewWritesAllThreeLists() {
        var l = ledger()
        XCTAssertEqual(l.unreviewedClosed.map(\.id), ["t2", "t1"])
        var d = ReviewDraft(tradeId: "t1")
        d.prefill(from: l.trade(id: "t1")!)
        d.from = "2026-03-02"; d.to = "2026-03-10"
        XCTAssertEqual(d.verdict, .mistake)
        XCTAssertEqual(d.text, "Moved the stop\n\nLesson: Leave it")
        XCTAssertEqual(d.blocker, "Pin at least one bar on the chart")
        d.togglePin("2026-03-05"); d.togglePin("2026-03-04")
        XCTAssertEqual(d.pins, ["2026-03-04", "2026-03-05"])
        XCTAssertEqual(d.blocker, "Answer at least the first why")
        d.whys[0] = "Fear"; d.whys[1] = "No plan for gaps"
        d.fix = "Set the stop as an order"
        d.promote = true
        d.rule = "Wait for the trigger"
        XCTAssertNil(d.blocker)
        let r = l.saveReview(d, cost: -400, anchors: [], inds: nil, now: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(l.tradeReviews.count, 1)
        XCTAssertEqual(r.cost, -400)
        XCTAssertEqual(l.playbooks[0].checklist.last, "Set the stop as an order")
        XCTAssertEqual(l.learnings.first?.text, "No plan for gaps")
        XCTAssertEqual(l.learnings.first?.tag, "Wait for the trigger")
        XCTAssertEqual(l.unreviewedClosed.map(\.id), ["t2"])

        // Editing replaces in place and fires no side effects again.
        var e = ReviewDraft(review: l.tradeReviews[0])
        e.text = "Edited"
        l.saveReview(e, cost: -400, anchors: [], inds: nil)
        XCTAssertEqual(l.tradeReviews.count, 1)
        XCTAssertEqual(l.tradeReviews[0].text, "Edited")
        XCTAssertEqual(l.playbooks[0].checklist.filter { $0 == "Set the stop as an order" }.count, 1)
        XCTAssertEqual(l.learnings.count, 1)

        l.reviewSkips = ["t2", "gone"]
        XCTAssertEqual(l.reviewSkips, ["t2"])
        XCTAssertTrue(l.unreviewedClosed.isEmpty)
    }
}

final class KeyPointTests: XCTestCase {
    func testParseIsForgiving() {
        let p = KeyPoints.parse("1. **Chasing opens** — you wrote it three times\n- no separator here\n\n• Stops - moved twice\nfourth\nfifth")
        XCTAssertEqual(p.count, 4)
        XCTAssertEqual(p[0], KeyPoint(head: "Chasing opens", body: "you wrote it three times"))
        XCTAssertEqual(p[1], KeyPoint(head: "", body: "no separator here"))
        XCTAssertEqual(p[2].head, "Stops")
    }
}

final class WidgetSnapshotTests: XCTestCase {
    func testSnapshotFromLedger() throws {
        var l = Ledger()
        l.trades = [
            Trade(raw: ["id": "a", "ticker": "NVDA", "status": "open", "entry": "2026-03-02", "stop": "128"]),
            Trade(raw: ["id": "b", "ticker": "MSFT", "status": "closed", "entry": "2026-02-02", "exit": "2026-02-10"]),
        ]
        l.raw["reviews"] = ["2026-03-05": ["valid": "yes", "meddle": "held", "grade": "A"]]
        l.coachDaily = (date: "2026-03-05", text: "Hold.")
        let now = Dates.date("2026-03-05")!.addingTimeInterval(12 * 3600)
        let s = WidgetSnapshot(ledger: l, now: now)
        XCTAssertTrue(s.loggedToday)
        XCTAssertEqual(s.open.map(\.ticker), ["NVDA"])
        XCTAssertEqual(s.open.first?.days, 3)
        XCTAssertEqual(s.toReview, 1)
        XCTAssertEqual(s.morningRead, "Hold.")
        let next = s.asOf(now.addingTimeInterval(86400))
        XCTAssertFalse(next.loggedToday)
        XCTAssertNil(next.morningRead)
        let round = try JSONDecoder().decode(WidgetSnapshot.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(round, s)
    }
}

final class WidgetLogTests: XCTestCase {
    func testLogDayAndOptimisticApply() {
        var l = Ledger()
        l.trades = [Trade(raw: ["id": "a", "ticker": "NVDA", "status": "open", "entry": "2026-03-02", "timeExit": "2026-03-09", "logs": [["date": "2026-03-03", "mark": "+120"], ["date": "2026-03-04", "mark": "-20"]]])]
        let now = Dates.date("2026-03-05")!.addingTimeInterval(12 * 3600)
        var s = WidgetSnapshot(ledger: l, now: now)
        XCTAssertEqual(s.open.first?.timeExitDays, 4)
        XCTAssertEqual(s.open.first?.mark, 100)
        XCTAssertEqual(s.week?.count, 7)
        XCTAssertTrue(s.asksValid)

        let streak = s.streak
        for e in [WidgetLogEntry(date: "2026-03-05", field: .valid, value: "yes"),
                  WidgetLogEntry(date: "2026-03-05", field: .meddle, value: "held")] {
            s.apply(e); l.logDay(e)
        }
        XCTAssertFalse(s.loggedToday)
        let g = WidgetLogEntry(date: "2026-03-05", field: .grade, value: "A")
        s.apply(g); l.logDay(g)
        XCTAssertTrue(s.loggedToday)
        XCTAssertEqual(s.streak, streak + 1)
        XCTAssertEqual(s.week?.last, "A")
        XCTAssertTrue(l.reviews["2026-03-05"]!.isLogged)
        XCTAssertEqual(WidgetSnapshot(ledger: l, now: now).loggedToday, true)

        // No open positions: "valid" is implied.
        var empty = Ledger()
        empty.logDay(WidgetLogEntry(date: "2026-03-05", field: .grade, value: "B"))
        XCTAssertEqual(empty.reviews["2026-03-05"]?.valid, "yes")
        // A tap for another day doesn't touch today's snapshot.
        var t = s
        t.apply(WidgetLogEntry(date: "2026-03-04", field: .grade, value: "F"))
        XCTAssertEqual(t, s)
    }
}

final class LockScreenTests: XCTestCase {
    func testOneQuestionAtATime() {
        var s = WidgetSnapshot.placeholder
        s.today = .init()
        XCTAssertEqual(s.nextQuestion?.field, .valid)
        XCTAssertEqual(s.logProgress, 0)
        s.apply(WidgetLogEntry(date: s.date, field: .valid, value: "yes"))
        XCTAssertEqual(s.nextQuestion?.field, .meddle)
        s.apply(WidgetLogEntry(date: s.date, field: .meddle, value: "held"))
        XCTAssertEqual(s.nextQuestion?.options.map(\.value), ["A", "B", "C", "D", "F"])
        XCTAssertEqual(s.logProgress, 2.0 / 3, accuracy: 1e-9)
        s.apply(WidgetLogEntry(date: s.date, field: .grade, value: "B"))
        XCTAssertNil(s.nextQuestion)
        XCTAssertTrue(s.loggedToday)

        // No open positions: validity isn't asked.
        var e = WidgetSnapshot(date: s.date, streak: 0, loggedToday: false, open: [], toReview: 0, morningRead: nil)
        XCTAssertEqual(e.nextQuestion?.field, .meddle)
        e.apply(WidgetLogEntry(date: e.date, field: .meddle, value: "held"))
        XCTAssertEqual(e.logProgress, 0.5)
    }

    func testPositionsByTimeExit() {
        let s = WidgetSnapshot.placeholder // NVDA exit 3d, AMD exit 0d, META none
        XCTAssertEqual(s.byTimeExit.map(\.ticker), ["AMD", "NVDA", "META"])
    }
}

final class ReviewSourceTests: XCTestCase {
    private let ix = [
        IndexDef(id: "a", name: "MGTN", members: []),
        IndexDef(id: "b", name: "Semis basket", members: []),
        IndexDef(id: "c", name: "Mag 7", members: []),
    ]

    func testBasketNameWinsEvenWithBars() {
        let s = ReviewLogic.defaultSource(ticker: " mgtn ", indices: ix, remembered: [:], hasBars: true)
        XCTAssertEqual(s.source, .index); XCTAssertEqual(s.ixId, "a")
        XCTAssertTrue(ReviewLogic.tickerIsBasket("mgtn", indices: ix))
    }

    func testRealTickerIsNotHijacked() {
        let s = ReviewLogic.defaultSource(ticker: "SEMIS", indices: ix, remembered: [:], hasBars: true)
        XCTAssertEqual(s.source, .symbol)
    }

    func testGuessesOnlyWithoutBars() {
        XCTAssertEqual(ReviewLogic.defaultSource(ticker: "MAG-7", indices: ix, remembered: [:], hasBars: false).ixId, "c")
        XCTAssertEqual(ReviewLogic.defaultSource(ticker: "SEMIS", indices: ix, remembered: [:], hasBars: false).ixId, "b")
        XCTAssertEqual(ReviewLogic.defaultSource(ticker: "XYZ", indices: ix, remembered: [:], hasBars: false).source, .symbol)
    }

    func testRememberedChoice() {
        let m = ReviewLogic.rememberSource([:], ticker: "xyz", ixId: "b")
        XCTAssertEqual(m, ["XYZ": "b"])
        XCTAssertEqual(ReviewLogic.defaultSource(ticker: "XYZ", indices: ix, remembered: m, hasBars: true).ixId, "b")
        XCTAssertEqual(ReviewLogic.rememberSource(m, ticker: "XYZ", ixId: nil), [:])
        // A remembered basket that was deleted is ignored.
        XCTAssertEqual(ReviewLogic.defaultSource(ticker: "XYZ", indices: ix, remembered: ["XYZ": "gone"], hasBars: true).source, .symbol)
    }

    func testChartSettingsKeepSourceMapAndUnknownKeys() {
        let json: JSONValue = .object([
            "sourceMap": .object(["XYZ": .string("b")]),
            "webOnly": .string("keep me"),
            "range": .string("1Y"),
        ])
        var s = ChartSettings(json: json)
        XCTAssertEqual(s.sourceMap, ["XYZ": "b"])
        s.range = "3M"
        let out = s.asJSON.objectValue!
        XCTAssertEqual(out["webOnly"]?.stringValue, "keep me")
        XCTAssertEqual(out["sourceMap"]?.objectValue?["XYZ"]?.stringValue, "b")
        XCTAssertEqual(out["range"]?.stringValue, "3M")
    }
}

import Foundation
import XCTest
@testable import PlaybookKit

final class LedgerTests: XCTestCase {
    let sample = """
    {"playbooks":[{"id":"pb1","type":"stocks-swing","fields":{"name":"Pullback","entryChecklist":["A","B"],"future":{"x":1}},"checklist":["Stop placed"],"questions":[]}],
     "trades":[{"id":"t1","pbId":"pb1","ticker":"AAPL","status":"closed","exit":"2026-12-01","wl":"W","pl":"+$300","r":1.5,"matched":"yes","grade":"A","rh":{"key":"rh-1"}},
               {"id":"t2","pbId":null,"ticker":"TSLA","status":"open","risk":"$200","logs":[{"date":"2026-12-10","mark":"-50","note":"","auto":true}]}],
     "reviews":{"2026-12-11":{"valid":"yes","meddle":"held","grade":"B","regime":"choppy","watching":"","sr":{"SPY":{"support":600}}}},
     "notes":[],"learnings":[],"chartSettings":{"range":"6m"},"indices":[{"id":"i1"}],"ts":1733990000123}
    """

    func decode() throws -> Ledger {
        try JSONDecoder().decode(Ledger.self, from: Data(sample.utf8))
    }

    func testRoundTripKeepsUnknownFields() throws {
        let ledger = try decode()
        let data = try JSONEncoder().encode(ledger)
        let again = try JSONDecoder().decode(Ledger.self, from: data)
        XCTAssertEqual(ledger, again)
        XCTAssertEqual(again.raw["ts"], .number(1733990000123))
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("1733990000123"))
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("1733990000123.0"))
    }

    func testTypedAccess() throws {
        let l = try decode()
        XCTAssertEqual(l.playbooks.first?.name, "Pullback")
        XCTAssertEqual(l.playbooks.first?.type, .stocksSwing)
        XCTAssertEqual(l.playbooks.first?.entryChecklist, ["A", "B"])
        XCTAssertEqual(l.openTrades.map(\.ticker), ["TSLA"])
        XCTAssertNil(l.openTrades.first?.pbId)
        XCTAssertEqual(l.closedTrades.first?.r, 1.5)
        XCTAssertTrue(l.reviews["2026-12-11"]!.isLogged)
        XCTAssertTrue(l.openTrades.first!.logs.first!.isAuto)
    }

    func testEditingKeepsSiblingFields() throws {
        var l = try decode()
        var pb = l.playbooks[0]
        pb.setField("thesis", "Trend continuation")
        l.upsert(pb)
        XCTAssertEqual(l.playbooks[0].fields["future"], ["x": 1])
        XCTAssertEqual(l.playbooks[0].field("thesis"), "Trend continuation")

        l.saveDailyReview(date: "2026-12-11", valid: "no", meddle: "tinkered", grade: "D", regime: nil, watching: " SPY ")
        let r = l.reviews["2026-12-11"]!
        XCTAssertEqual(r.grade, "D")
        XCTAssertEqual(r.watching, "SPY")
        XCTAssertEqual(r.raw["regime"], .null)
        XCTAssertNotNil(r.raw["sr"], "support/resistance dots survive a review save")
    }

    func testDeleteRobinhoodTradeIgnoresItsKey() throws {
        var l = try decode()
        l.deleteTrade(id: "t1")
        XCTAssertNil(l.trade(id: "t1"))
        XCTAssertEqual(l.rhIgnored, ["rh-1"])
    }

    func testPatchOnlyCarriesChangedKeys() throws {
        let base = try decode()
        XCTAssertNil(LedgerPatch.diff(from: base, to: base))
        var next = base
        next.notes = [Note.new(text: "hi")]
        next.raw["chartSettings"] = nil
        let patch = try XCTUnwrap(LedgerPatch.diff(from: base, to: next))
        XCTAssertEqual(Array(patch.set.keys), ["notes"])
        XCTAssertEqual(patch.unset, ["chartSettings"])
        XCTAssertEqual(patch.applied(to: base), next)
    }

    func testNumbers() {
        XCTAssertEqual(Numbers.parse("+$1,200"), 1200)
        XCTAssertEqual(Numbers.parse("-350.5"), -350.5)
        XCTAssertEqual(Numbers.parse("12abc"), 12)
        XCTAssertNil(Numbers.parse("abc"))
        XCTAssertNil(Numbers.parse(""))
        XCTAssertEqual(Numbers.money(-350.4), "-$350")
        XCTAssertEqual(Numbers.money(1200), "+$1,200")
        XCTAssertEqual(Numbers.rMultiple(pl: "+$300", risk: "$200"), 1.5)
        XCTAssertNil(Numbers.rMultiple(pl: "300", risk: "1%"))
        XCTAssertEqual(Numbers.sanitize("-1-2.3.4x", signed: true), "-12.34")
        XCTAssertEqual(Numbers.sanitize("-5", signed: false), "5")
    }

    func testStats() throws {
        let l = try decode()
        let s = LedgerStats(ledger: l)
        XCTAssertEqual(s.wins, 1)
        XCTAssertEqual(s.losses, 0)
        XCTAssertEqual(s.avgR, 1.5)
        XCTAssertEqual(s.totalPL, 300)
        XCTAssertEqual(s.matchRate, 1)
        XCTAssertEqual(s.heldRate, 1)
        XCTAssertEqual(s.byPlaybook.map(\.name), ["Pullback"])
        XCTAssertEqual(Grades.average(["A", "B"]), "A")
        XCTAssertEqual(Grades.average(["C", "F"]), "D")
        XCTAssertNil(Grades.average([]))
    }

    func testStreakSkipsWeekends() {
        // Fri Dec 11 2026, Mon Dec 14 2026.
        let logged = DailyReview(raw: ["valid": "yes", "meddle": "held", "grade": "A"])
        let reviews = ["2026-12-10": logged, "2026-12-11": logged, "2026-12-14": logged]
        let monday = Dates.date("2026-12-14")!.addingTimeInterval(12 * 3600)
        XCTAssertEqual(Grades.streak(reviews: reviews, today: monday), 3)
        let tuesday = Dates.date("2026-12-15")!.addingTimeInterval(12 * 3600)
        XCTAssertEqual(Grades.streak(reviews: reviews, today: tuesday), 3, "today not logged yet")
        let wednesday = Dates.date("2026-12-16")!.addingTimeInterval(12 * 3600)
        XCTAssertEqual(Grades.streak(reviews: reviews, today: wednesday), 0)
    }

    func testAuthorizeURLAsksForAccountPicker() {
        let url = APIClient(token: nil).authorizeURL(challenge: "c", state: "s")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        XCTAssertEqual(items.first { $0.name == "prompt" }?.value, "select_account")
        XCTAssertEqual(url.path, "/api/mobile/auth/start")
    }

    func testCoachDailyAndAttachments() throws {
        var l = try decode()
        XCTAssertNil(l.coachDaily)
        l.coachDaily = (date: "2026-12-12", text: "Hold stops.")
        XCTAssertEqual(l.coachDaily?.text, "Hold stops.")
        var t = Trade(raw: [
            "id": "t9",
            "images": [["id": "img1", "mime": "image/png", "name": "a.png"], ["kind": "index", "def": ["x": 1]]],
            "logs": [["date": "2026-12-01", "images": [["id": "img2", "mime": "image/jpeg"]]]],
        ])
        XCTAssertEqual(t.allImages.map(\.id), ["img1", "img2"])
        t.images = t.images + [Attachment(raw: ["id": "img3", "mime": "image/png"])]
        XCTAssertEqual(t.images.count, 3, "non-image attachments are kept")
    }

    func testBarSeries() throws {
        let json = #"{"ok":true,"series":{"SPY":{"d":["2026-12-10","2026-12-11"],"o":[1,2],"h":[2,3],"l":[0.5,1.5],"c":[1.5,2.5],"v":[100,200]}},"errors":{}}"#
        let res = try JSONDecoder().decode(BarsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(res.series["SPY"]?.bars.last?.c, 2.5)
        XCTAssertEqual(res.series["SPY"]?.count, 2)
    }
}

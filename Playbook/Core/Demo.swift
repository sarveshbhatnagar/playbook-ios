import Foundation
import PlaybookKit

/// Sample data for screenshots and the simulator: launch with `-demo`
/// (and `-tab N` to open a tab). Debug builds only; never syncs.
enum Demo {
    #if DEBUG
    static let isOn = ProcessInfo.processInfo.arguments.contains("-demo")
    #else
    static let isOn = false
    #endif

    static var ledger: Ledger {
        let cal = Calendar.current
        func day(_ offset: Int) -> String { Dates.iso(cal.date(byAdding: .day, value: offset, to: Date())!) }
        let json = """
        {
          "playbooks": [
            {"id":"pb1","type":"stocks-swing","fields":{"name":"Pullback to 20 EMA long","thesis":"Strong trends pause at the 20 EMA before resuming","regime":"SPY above its 50-day SMA","trigger":"Daily close back above the prior day's high after touching the 20 EMA","entryPlan":"Buy the close of the trigger day","bias":"Long","catalyst":"Sector in an uptrend","entryZone":"Within 2% of the 20 EMA","size":"Risk 1% between entry and stop","hold":"3–15 days","maxRisk":"1% of account","stop":"Daily close below the pullback low","target":"Prior swing high, or 2R","timeExit":"Exit if no new high within 5 days","quality":"A","riskRating":"low","entryChecklist":["Pulled back to the 20 EMA, not through it","Trigger bar volume above average","Stop and size set before entering"],"exitChecklist":["Exiting at the stop, target or time exit"]},"checklist":["Stop order placed at entry","No earnings before the time exit"],"questions":[]},
            {"id":"pb2","type":"options","fields":{"name":"Post-earnings IV crush","thesis":"Implied vol overshoots into earnings and collapses after","quality":"B","riskRating":"medium"},"checklist":[],"questions":[]}
          ],
          "trades": [
            {"id":"t1","pbId":"pb1","ticker":"NVDA","status":"open","entry":"\(day(-4))","risk":"$250","structure":"40 shares","stop":"Close below 128.40","target":"142 prior high","timeExit":"\(day(3))","notes":"Clean pullback, volume dried up","checklist":[{"text":"Stop order placed at entry","done":true},{"text":"No earnings before the time exit","done":false}],"logs":[{"date":"\(day(-3))","mark":"-60","note":"Dipped to the EMA"},{"date":"\(day(-1))","mark":"180","note":"Trigger confirmed"}]},
            {"id":"t2","pbId":"pb1","ticker":"AMD","status":"planned","risk":"$200","stop":"Below 151","target":"2R"},
            {"id":"t3","pbId":"pb1","ticker":"MSFT","status":"closed","entry":"\(day(-20))","exit":"\(day(-12))","risk":"$250","wl":"W","pl":"+520","r":2.08,"matched":"yes","grade":"A","exitReason":"target","well":"Waited for the trigger","lesson":"Patience at the EMA pays"},
            {"id":"t4","pbId":"pb2","ticker":"NFLX","status":"closed","entry":"\(day(-15))","exit":"\(day(-14))","risk":"$300","wl":"L","pl":"-180","r":-0.6,"matched":"no","grade":"C","exitReason":"discretionary","mistake":"Sized up after a win","rh":{"key":"rh-demo"}},
            {"id":"t5","pbId":"pb1","ticker":"META","status":"closed","entry":"\(day(-10))","exit":"\(day(-6))","risk":"$250","wl":"W","pl":"+260","r":1.04,"matched":"yes","grade":"B","exitReason":"time"}
          ],
          "reviews": {
            "\(day(-1))": {"valid":"yes","meddle":"held","grade":"A","regime":"uptrend","watching":"NVDA 142, AMD pullback"},
            "\(day(-2))": {"valid":"yes","meddle":"held","grade":"B","regime":"mild-uptrend","watching":""},
            "\(day(-3))": {"valid":"yes","meddle":"tinkered","grade":"C","regime":"choppy","watching":"SPY 600"}
          },
          "notes": [{"id":"n1","date":"\(Dates.iso())","ts":\(Int64(Date().timeIntervalSince1970 * 1000)),"text":"Didn't chase the open. Felt the urge, logged it instead.","images":[]}],
          "learnings": [
            {"id":"ln1","date":"\(day(-12))","ts":1,"text":"Never size up right after a win.","tag":"Risk","pinned":true},
            {"id":"ln2","date":"\(day(-6))","ts":2,"text":"The time exit is part of the plan, not a suggestion.","tag":"Exits","pinned":false}
          ],
          "coachDaily": {"date":"\(Dates.iso())","text":"Your last three closes matched the playbook and averaged +1.2R. The one drift was NFLX, sized up after a win. Today: one setup, planned size, no adds."},
          "tradeReviews": [], "reviewSkips": [], "learnInsights": null, "preTradeQs": [], "indices": [{"id":"ix1","name":"Semis","weighting":"equal","members":[{"t":"NVDA","w":""},{"t":"AMD","w":""},{"t":"AVGO","w":""}]},{"id":"ix2","name":"SPY","weighting":"equal","members":[{"t":"SPY","w":""}]}],
          "chartSettings": {"chartId":"ix1","range":"3M","tf":"D","volWidth":true,"volBright":true,"inds":{"sma1":{"on":true,"p":20},"sma2":{"on":true,"p":50},"rsi":{"on":true,"p":14}},"anchors":{}}, "rhIgnored": []
        }
        """
        var l = (try? JSONDecoder().decode(Ledger.self, from: Data(json.utf8))) ?? Ledger()
        // Support / resistance readings on the last few demo bars.
        if let ix = l.indices.first, let built = IndexEngine.build(ix, series: Dictionary(uniqueKeysWithValues: ix.tickers.map { ($0, bars($0)) })) {
            for b in built.bars.suffix(12).enumerated().filter({ $0.offset % 3 == 0 }).map(\.element) {
                l.setSr(date: b.d, key: ix.srKey, side: .support, price: b.l * 0.99)
                l.setSr(date: b.d, key: ix.srKey, side: .resistance, price: b.h * 1.01)
            }
        }
        return l
    }

    /// A deterministic random walk of weekday bars ending today.
    static func bars(_ ticker: String) -> BarSeries {
        var seed: UInt64
        seed = ticker.unicodeScalars.reduce(UInt64(7)) { $0 &* 31 &+ UInt64($1.value) }
        func rnd() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double(seed >> 11) / Double(1 << 53)
        }
        let cal = Calendar.current
        var days: [String] = []
        var d = Date()
        while days.count < 300 {
            let wd = cal.component(.weekday, from: d)
            if wd != 1, wd != 7 { days.append(Dates.iso(d)) }
            d = cal.date(byAdding: .day, value: -1, to: d)!
        }
        days.reverse()
        var price = 50 + rnd() * 150
        var o: [Double] = [], h: [Double] = [], lo: [Double] = [], c: [Double] = [], v: [Double] = []
        for _ in days {
            let open = price * (1 + (rnd() - 0.5) * 0.01)
            let close = open * (1 + (rnd() - 0.47) * 0.04)
            o.append(open); c.append(close)
            h.append(max(open, close) * (1 + rnd() * 0.015))
            lo.append(min(open, close) * (1 - rnd() * 0.015))
            v.append(1_000_000 * (0.5 + rnd() * 2))
            price = close
        }
        return BarSeries(d: days, o: o, h: h, l: lo, c: c, v: v)
    }
}

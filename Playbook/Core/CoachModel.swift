import Foundation
import Observation
import PlaybookKit

/// The AI coach: opt-in, chat, and the proactive reads the web pushes on its
/// own (morning read, a nudge after a rough day, a debrief after a close).
/// Same rules as the web; see lib/coachCore.ts in rvsblabs/revalent.
@MainActor
@Observable
final class CoachModel {
    private(set) var status: CoachStatus?
    private(set) var messages: [ChatMessage] = []
    private(set) var sending = false
    var error: String?
    /// A proactive message arrived that the user hasn't opened yet.
    var unread = false
    private(set) var dailyPending = false
    private(set) var dailyFailed = false

    private let auth: AuthManager

    init(auth: AuthManager) { self.auth = auth }

    var available: Bool { status?.configured == true && status?.optedIn == true }

    func loadStatus() async {
        if Demo.isOn {
            status = CoachStatus(configured: true, optedIn: true, premium: true, limit: 2, remaining: nil)
            return
        }
        status = try? await auth.client.coachStatus()
    }

    func setConsent(_ optIn: Bool) async {
        do { status = try await auth.client.setCoachConsent(optIn) } catch { self.error = describe(error) }
    }

    /// A message the user typed. Counts against the free daily cap.
    func send(_ text: String) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !sending else { return }
        messages.append(ChatMessage(role: .user, content: t))
        sending = true
        error = nil
        defer { sending = false }
        do {
            let res = Demo.isOn
                ? CoachAnswer(ok: true, answer: "Your NVDA plan is clean. Hold the stop at 128.40.", error: nil, remaining: nil, limit: nil)
                : try await auth.client.askCoach(messages)
            if res.ok, let a = res.answer {
                messages.append(ChatMessage(role: .assistant, content: a))
                if let st = status, let rem = res.remaining {
                    status = CoachStatus(configured: st.configured, optedIn: st.optedIn, premium: st.premium, limit: st.limit, remaining: rem)
                }
            } else {
                error = res.errorMessage
                if res.error == "limit-reached", let st = status {
                    status = CoachStatus(configured: st.configured, optedIn: st.optedIn, premium: st.premium, limit: st.limit, remaining: 0)
                }
            }
        } catch {
            self.error = describe(error)
        }
    }

    /// A read the user didn't ask for: shown in the chat, flagged unread.
    /// Doesn't count against the free cap.
    func pushProactive(_ prompt: String) {
        guard available, !Demo.isOn else { return }
        Task {
            guard let res = try? await auth.client.askCoachProactive(prompt), res.ok, let a = res.answer else { return }
            messages.append(ChatMessage(role: .assistant, content: a))
            unread = true
        }
    }

    /// Today's morning read, fetched at most once a day and cached in the
    /// ledger's `coachDaily`, exactly as the web does.
    func refreshDailyRead(store: LedgerStore, force: Bool = false) async {
        guard available, !dailyPending, !Demo.isOn else { return }
        let today = Dates.iso()
        if !force, store.ledger.coachDaily?.date == today { return }
        dailyPending = true
        dailyFailed = false
        defer { dailyPending = false }
        let prompt = "Give me my morning read: the single most important process signal in my ledger right now (drift cost, meddling pattern, EV calibration, heat, streak) and what to hold myself to today. 2-3 sentences."
        if let res = try? await auth.client.askCoachProactive(prompt), res.ok, let a = res.answer {
            store.update { $0.coachDaily = (date: today, text: a) }
        } else {
            dailyFailed = true
        }
    }

    private(set) var notesPending = false
    private(set) var notesFailed = false

    /// The week's notes read, regenerated only when the notes change.
    /// Proactive, so it doesn't count against the free cap.
    func refreshNotesRead(store: LedgerStore, force: Bool = false) async {
        guard available, !notesPending, !Demo.isOn else { return }
        let notes = KeyPoints.notesInWindow(store.ledger.notes)
        guard !notes.isEmpty else { return }
        let sig = KeyPoints.signature(notes)
        if !force, store.ledger.coachNotes?.sig == sig { return }
        notesPending = true
        notesFailed = false
        defer { notesPending = false }
        if let res = try? await auth.client.askCoachProactive(KeyPoints.prompt(KeyPoints.formatForPrompt(notes))), res.ok, let a = res.answer {
            store.update { $0.coachNotes = (Dates.iso(), sig, a) }
        } else {
            notesFailed = true
        }
    }

    private(set) var distilling = false
    var distillError: String?

    /// Learnings → the 3-5 rules that matter most, cached in `learnInsights`.
    /// Uses an ordinary coach question, so it counts against the free cap, as on the web.
    func distillLearnings(store: LedgerStore) async {
        guard !distilling else { return }
        distillError = nil
        if Demo.isOn {
            store.update { $0.learnInsights = (Date().timeIntervalSince1970 * 1000, "· Never size up right after a win\n· Respect the time exit\n· Wait for the trigger bar") }
            return
        }
        guard available else {
            distillError = status?.configured == false ? "The coach isn't configured on the server yet." : "Turn on the coach first."
            return
        }
        distilling = true
        defer { distilling = false }
        let prompt = "Distill my saved learnings AND the lessons on my closed trades into the 3-5 rules that matter most. Merge duplicates, surface patterns I keep repeating, and flag any learning my trade data contradicts. Format: one line per rule, starting with \"· \", max 12 words each. Nothing else."
        do {
            let res = try await auth.client.askCoach([ChatMessage(role: .user, content: prompt)])
            if res.ok, let a = res.answer {
                store.update { $0.learnInsights = (Date().timeIntervalSince1970 * 1000, a) }
                if let st = status, let rem = res.remaining {
                    status = CoachStatus(configured: st.configured, optedIn: st.optedIn, premium: st.premium, limit: st.limit, remaining: rem)
                }
            } else {
                distillError = res.errorMessage
            }
        } catch {
            distillError = "The coach couldn't respond. Try again."
        }
    }

    func reset() {
        status = nil
        messages = []
        unread = false
    }

    private func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "Something went wrong."
    }
}

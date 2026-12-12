import PlaybookKit
import SwiftUI

/// Chat with the coach. First use asks for consent, because the coach reads
/// the whole ledger.
struct CoachView: View {
    @Environment(CoachModel.self) private var coach
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @FocusState private var focused: Bool

    private let starters = [
        "What's my biggest process leak right now?",
        "Which playbook should I trust most, and why?",
        "Am I meddling more than last month?",
    ]

    var body: some View {
        NavigationStack {
            Group {
                if let st = coach.status, !st.configured {
                    message("The coach isn't set up on the server yet.")
                } else if let st = coach.status, !st.optedIn {
                    consent
                } else if coach.status == nil {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    chat
                }
            }
            .background(Theme.bg)
            .navigationTitle("Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await coach.loadStatus() }
            .onAppear { coach.unread = false }
        }
    }

    private var consent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("A coach that reads your ledger").font(Theme.serif(26, weight: .medium))
                Text("The coach sends your playbooks, trades, daily reviews and notes to an AI model so it can point at specific patterns: drift, meddling, sizing, what your best setups have in common. It never gives buy or sell advice.")
                    .font(Theme.serif(17)).foregroundStyle(Theme.muted)
                Text("Free accounts get \(coach.status?.limit ?? 2) messages a day; premium is unlimited. Morning reads and debriefs after a close don't count.")
                    .font(.subheadline).foregroundStyle(Theme.dim)
                Button {
                    Task { await coach.setConsent(true) }
                } label: {
                    Text("TURN ON THE COACH")
                        .font(Theme.mono(14, weight: .semibold))
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Theme.gold).foregroundStyle(Theme.bg)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                .buttonStyle(.plain)
                if let e = coach.error { Text(e).foregroundStyle(Theme.red).font(.footnote) }
            }
            .padding(20)
        }
    }

    private var chat: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if coach.messages.isEmpty {
                            Text("Ask about your process. The coach sees your whole ledger.")
                                .font(Theme.serif(17)).foregroundStyle(Theme.muted)
                            ForEach(starters, id: \.self) { s in
                                Button(s) { send(s) }
                                    .font(Theme.serif(16))
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Theme.panel)
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.border))
                                    .buttonStyle(.plain)
                            }
                        }
                        ForEach(coach.messages) { m in bubble(m).id(m.id) }
                        if coach.sending {
                            HStack(spacing: 8) { ProgressView(); Text("Reading your ledger…").font(.footnote).foregroundStyle(Theme.dim) }
                                .id("pending")
                        }
                        if let e = coach.error { Text(e).font(.footnote).foregroundStyle(Theme.red) }
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: coach.messages.count) { _, _ in
                    withAnimation { proxy.scrollTo(coach.messages.last?.id, anchor: .bottom) }
                }
            }
            composer
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let rem = coach.status?.remaining {
                Text("\(rem) free message\(rem == 1 ? "" : "s") left today")
                    .font(Theme.mono(11)).foregroundStyle(rem == 0 ? Theme.red : Theme.dim)
            }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Ask the coach", text: $draft, axis: .vertical)
                    .focused($focused)
                    .lineLimit(1 ... 5)
                    .padding(10)
                    .background(Theme.bg)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.border))
                Button { send(draft) } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 30))
                }
                .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || coach.sending || coach.status?.remaining == 0)
                .accessibilityLabel("Send")
            }
        }
        .padding(12)
        .background(Theme.panel)
    }

    private func send(_ text: String) {
        draft = ""
        Task { await coach.send(text) }
    }

    private func bubble(_ m: ChatMessage) -> some View {
        HStack {
            if m.role == .user { Spacer(minLength: 40) }
            Text(m.content)
                .font(Theme.serif(16))
                .foregroundStyle(m.role == .user ? Theme.bg : Theme.text2)
                .padding(12)
                .background(m.role == .user ? Theme.gold : Theme.panel)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(m.role == .user ? .clear : Theme.border))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .textSelection(.enabled)
            if m.role == .assistant { Spacer(minLength: 40) }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text).font(Theme.serif(17)).foregroundStyle(Theme.muted).padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Toolbar button that opens the coach, with a dot for unread reads.
struct CoachButton: View {
    @Environment(CoachModel.self) private var coach
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Image(systemName: "sparkles")
                .overlay(alignment: .topTrailing) {
                    if coach.unread { Circle().fill(Theme.gold).frame(width: 8, height: 8).offset(x: 4, y: -4) }
                }
        }
        .accessibilityLabel(coach.unread ? "Coach, new message" : "Coach")
        .sheet(isPresented: $open) { CoachView() }
    }
}

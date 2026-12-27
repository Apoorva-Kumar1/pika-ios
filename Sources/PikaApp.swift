import SwiftUI

@main
struct PikaApp: App {
    @StateObject private var assistant = Assistant()

    var body: some Scene {
        WindowGroup {
            ContentView(assistant: assistant, store: assistant.store, reminders: assistant.reminders)
        }
    }
}

struct ContentView: View {
    @ObservedObject var assistant: Assistant
    @ObservedObject var store: ModelStore
    @ObservedObject var reminders: Reminders
    @State private var typed = ""
    @State private var showReminders = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                aiBar
                chat
                Text(status).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                talkButton
                HStack {
                    TextField("Or type here", text: $typed).textFieldStyle(.roundedBorder).onSubmit(send)
                    Button("Send", action: send).disabled(typed.isEmpty || assistant.mode != .idle)
                }
            }
            .padding()
            .navigationTitle("Pika")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Reminders (\(reminders.items.count))") { reminders.tidy(); showReminders = true }
            }
            .sheet(isPresented: $showReminders) { reminderList }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                assistant.freeMemory()
            }
        }
    }

    private var status: String {
        switch assistant.mode {
        case .idle: return "Tap Talk and speak"
        case .listening: return assistant.hearing.isEmpty ? "Listening" : assistant.hearing
        case .thinking: return "Thinking"
        }
    }

    private var talkButton: some View {
        Button { assistant.talk() } label: {
            Label(assistant.mode == .listening ? "Done" : "Talk", systemImage: "mic.fill")
                .font(.title2.bold()).frame(maxWidth: .infinity).padding(.vertical, 10)
        }
        .buttonStyle(.borderedProminent)
        .tint(assistant.mode == .listening ? .red : .green)
        .disabled(assistant.mode == .thinking)
    }

    private var chat: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(assistant.messages) { m in
                        Text(m.text)
                            .padding(10)
                            .background(m.mine ? Color.green.opacity(0.25) : Color.gray.opacity(0.18))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .frame(maxWidth: .infinity, alignment: m.mine ? .trailing : .leading)
                            .id(m.id)
                    }
                }
            }
            .onChange(of: assistant.messages.count) { _ in
                if let last = assistant.messages.last { withAnimation { scroll.scrollTo(last.id, anchor: .bottom) } }
            }
        }
    }

    @ViewBuilder private var aiBar: some View {
        switch store.state {
        case .missing:
            Button("Download the on-phone AI (\(ModelStore.megabytes) MB)") { store.download() }
        case .downloading(let done):
            HStack {
                ProgressView(value: done)
                Text("\(Int(done * 100))%").monospacedDigit()
                Button("Cancel") { store.cancel() }
            }
        case .ready:
            HStack {
                Label("AI on this phone", systemImage: "checkmark.circle").font(.footnote)
                Spacer()
                Button("Delete AI", role: .destructive) { assistant.deleteAI() }.font(.footnote)
                    .disabled(assistant.mode != .idle)
            }
        case .failed(let why):
            VStack { Text(why).font(.footnote); Button("Try again") { store.download() } }
        }
    }

    private var reminderList: some View {
        NavigationStack {
            List {
                if reminders.items.isEmpty { Text("No reminders yet") }
                ForEach(reminders.items) { r in
                    VStack(alignment: .leading) {
                        Text(r.about)
                        Text(r.at.formatted(date: .abbreviated, time: .shortened)).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .onDelete { places in reminders.remove(places.map { reminders.items[$0] }) }
            }
            .navigationTitle("Reminders")
            .toolbar { Button("Done") { showReminders = false } }
        }
    }

    private func send() {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, assistant.mode == .idle else { return }
        typed = ""
        assistant.handle(text)
    }
}

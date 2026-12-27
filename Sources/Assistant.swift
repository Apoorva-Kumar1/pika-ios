import Foundation

struct Message: Identifiable {
    let id = UUID()
    let mine: Bool
    let text: String
}

final class Assistant: ObservableObject {
    enum Mode { case idle, listening, thinking }

    @Published var messages = [Message(mine: false, text: "Hi, I'm Pika. Try \"remind me in 1 minute to drink water\".")]
    @Published var mode = Mode.idle
    @Published var hearing = ""

    let voice: Voice
    let reminders: Reminders
    let store = ModelStore()
    private var ai: LocalAI?
    private var history: [(user: String, pika: String)] = []

    init() {
        let voice = Voice()
        self.voice = voice
        reminders = Reminders(voice: voice)
    }

    func talk() {
        switch mode {
        case .listening: voice.end()
        case .thinking: break
        case .idle:
            mode = .listening
            hearing = ""
            voice.listen(update: { self.hearing = $0 }, done: { result in
                self.hearing = ""
                self.mode = .idle
                switch result {
                case .success(let text): if text.isEmpty { self.reply("I didn't catch that.") } else { self.handle(text) }
                case .failure(let error): self.reply(error.localizedDescription)
                }
            })
        }
    }

    func handle(_ text: String) {
        messages.append(Message(mine: true, text: text))
        reminders.tidy()
        switch Commands.understand(text) {
        case .add(let date, let about):
            mode = .thinking
            reminders.add(Reminder(at: date, about: about)) { ok in
                self.mode = .idle
                self.reply(ok ? "Okay. \(about), \(self.say(date))." : "Allow notifications for Pika in Settings, then try again.")
            }
        case .needsTime: reply("When? Try, remind me in ten minutes to drink water.")
        case .list:
            let next = reminders.items.prefix(5).map { "\($0.about), \(say($0.at))" }
            reply(next.isEmpty ? "You have no reminders." : next.joined(separator: ". ") + ".")
        case .clear: reminders.remove(reminders.items); reply("All reminders deleted.")
        case .undo:
            if let last = reminders.items.max(by: { $0.made < $1.made }) {
                reminders.remove([last]); reply("Deleted \(last.about).")
            } else { reply("You have no reminders.") }
        case .time: reply("It's \(Date().formatted(date: .omitted, time: .shortened)).")
        case .chat(let question): ask(question)
        }
    }

    private func ask(_ question: String) {
        guard store.state == .ready else {
            reply("I can do reminders and the time now. Download the AI to chat with me.")
            return
        }
        mode = .thinking
        let ai = self.ai ?? LocalAI(path: store.file.path)
        self.ai = ai
        ai.answer(question, history: history) { result in
            DispatchQueue.main.async {
                self.mode = .idle
                switch result {
                case .success(let answer):
                    self.history = Array((self.history + [(user: question, pika: answer)]).suffix(2))
                    self.reply(answer)
                case .failure(let error): self.reply(error.localizedDescription)
                }
            }
        }
    }

    func deleteAI() {
        ai?.unload()
        ai = nil
        store.delete()
    }

    func freeMemory() { ai?.unload() }

    private func reply(_ text: String) {
        messages.append(Message(mine: false, text: text))
        voice.say(text)
    }

    private func say(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return "at \(time)" }
        if Calendar.current.isDateInTomorrow(date) { return "tomorrow at \(time)" }
        return "on \(date.formatted(date: .abbreviated, time: .omitted)) at \(time)"
    }
}

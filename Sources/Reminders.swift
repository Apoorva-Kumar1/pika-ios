import Foundation
import UserNotifications

struct Reminder: Codable, Identifiable, Equatable {
    var id = UUID()
    var at: Date
    var about: String
    var made = Date()
    var sound: String { "\(id.uuidString).caf" }
}

/// Keeps reminders and hands them to iOS, which delivers them even if the app is closed.
final class Reminders: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    @Published private(set) var items: [Reminder] = []
    private let center = UNUserNotificationCenter.current()
    private let voice: Voice

    init(voice: Voice) {
        self.voice = voice
        super.init()
        if let data = UserDefaults.standard.data(forKey: "reminders"),
           let saved = try? JSONDecoder().decode([Reminder].self, from: data) { items = saved }
        center.delegate = self
        tidy()
    }

    func add(_ reminder: Reminder, done: @escaping (Bool) -> Void) {
        center.requestAuthorization(options: [.alert, .sound]) { allowed, _ in
            DispatchQueue.main.async {
                guard allowed else { done(false); return }
                self.voice.record("Reminder. \(reminder.about). Again, \(reminder.about).", name: reminder.sound) { hasSound in
                    let content = UNMutableNotificationContent()
                    content.title = "Pika"
                    content.body = reminder.about
                    content.sound = hasSound ? UNNotificationSound(named: UNNotificationSoundName(reminder.sound)) : .default
                    let trigger = UNTimeIntervalNotificationTrigger(
                        timeInterval: max(1, reminder.at.timeIntervalSinceNow), repeats: false)
                    self.center.add(UNNotificationRequest(identifier: reminder.id.uuidString, content: content, trigger: trigger)) { error in
                        DispatchQueue.main.async {
                            if error == nil { self.items.append(reminder); self.save() }
                            done(error == nil)
                        }
                    }
                }
            }
        }
    }

    func remove(_ gone: [Reminder]) {
        center.removePendingNotificationRequests(withIdentifiers: gone.map { $0.id.uuidString })
        gone.forEach(deleteSound)
        items.removeAll { gone.contains($0) }
        save()
    }

    /// Drops reminders that have already gone off.
    func tidy() {
        let old = items.filter { $0.at < Date().addingTimeInterval(-60) }
        guard !old.isEmpty else { return }
        old.forEach(deleteSound)
        items.removeAll { old.contains($0) }
        save()
    }

    private func deleteSound(_ r: Reminder) {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: library.appendingPathComponent("Sounds").appendingPathComponent(r.sound))
    }

    private func save() {
        items.sort { $0.at < $1.at }
        UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: "reminders")
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler show: @escaping (UNNotificationPresentationOptions) -> Void) {
        show([.banner, .list, .sound])
    }
}

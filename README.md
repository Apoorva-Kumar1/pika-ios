# Pika for iPhone (version 0.1)

A barebones voice assistant for iOS 16.4 or later. Tap Talk, speak, and Pika answers out loud through the phone or a Bluetooth headset.

- **Reminders and time:** plain code, no AI, so they work offline.
- **Chat:** Qwen2.5 0.5B, running on the phone through llama.cpp. No API key. The model is a one-time 491 MB download inside the app.
- **Reminder alerts:** delivered by iOS even when the app is closed, using a recorded spoken alert. Silent mode mutes them. Don't rely on them for medicine or anything urgent.
- **Speech to text:** on the phone when iOS supports it for your language. Otherwise iOS sends the audio to Apple.

## Build it without a Mac

1. Make a new **public** GitHub repository.
2. Unzip this project. Choose **Add file > Upload files** and drag in everything that is inside the folder, including `.github`.
3. Open the **Actions** tab. When "Build iPhone app" is green, open it and download **Pika-ipa**.
4. Unzip that to get `Pika.ipa`.

If it's red, download **build-log** from the same page.

## Put it on your iPhone from Windows

1. Install Sideloadly from its official site, and connect the iPhone by cable.
2. Drop `Pika.ipa` in and sign in with a free Apple ID. This gives that program your Apple ID, so use a spare one.
3. On the iPhone, trust the app under **Settings > General > VPN & Device Management**, and turn on **Settings > Privacy & Security > Developer Mode**.
4. It stops opening after 7 days. Install it again to renew it.

## Files

- `Sources/Commands.swift`: understands reminders and times
- `Sources/LocalAI.swift`: runs the AI model
- `Sources/Voice.swift`: listening and talking
- `Sources/Reminders.swift`: saves and schedules reminders
- `Sources/Assistant.swift`, `PikaApp.swift`: ties it together, and the screen

import BackgroundTasks
import Flutter
import UIKit
import UserNotifications

/// The iPhone's half of lib/phone.dart: meeting reminders and news with the app closed, tapped notifications, sharing.
///
/// iPhones only let an app start a live countdown through Apple's paid push service, so here a meeting gets a
/// notification at the chosen time and another when it starts. The live time bar is inside the app.
final class Phone: NSObject, UNUserNotificationCenterDelegate {
  static let shared = Phone()
  private static let task = "org.aaruush.crew.news"
  private let center = UNUserNotificationCenter.current()
  private var channel: FlutterMethodChannel?
  private var ready = false  // the app has asked what opened it, so later taps can go straight to it
  private var launchedBy: [String: String]?

  /// What the app last handed over. See Phone.sync in lib/phone.dart.
  private var state: [String: Any]? {
    get {
      UserDefaults.standard.data(forKey: "crew").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
    set {
      UserDefaults.standard.set(newValue.flatMap { try? JSONSerialization.data(withJSONObject: $0) }, forKey: "crew")
    }
  }

  /// Has to run before the app finishes launching.
  func start() {
    center.delegate = self
    BGTaskScheduler.shared.register(forTaskWithIdentifier: Phone.task, using: .main) { task in
      self.askForNextCheck()
      let work = Task { @MainActor in task.setTaskCompleted(success: await self.check()) }
      task.expirationHandler = { work.cancel() }
    }
    NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
      if self.state != nil { self.askForNextCheck() }
    }
  }

  func connect(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "crew/phone", binaryMessenger: messenger)
    channel?.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "version":
      result(Bundle.main.infoDictionary?["CFBundleShortVersionString"])
    case "share":
      share(call.arguments as? String ?? "")
      result(nil)
    case "permission":
      permission(result)
    case "askPermission":
      center.requestAuthorization(options: [.alert, .sound]) { _, _ in self.permission(result) }
    case "openSettings":
      if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
      result(nil)
    case "sync":
      if let text = call.arguments as? String, let new = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] {
        state = new
        // Read in the app, so it can leave the notification centre too.
        if new["unread"] as? Int == 0 { takeDown { $0.hasPrefix("note:") } }
        plan()
      }
      result(nil)
    case "pull":
      Task { @MainActor in _ = await self.check() }
      result(nil)
    case "clear":
      clear()
      result(nil)
    case "launchedBy":
      ready = true
      result(launchedBy)
      launchedBy = nil
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func permission(_ result: @escaping FlutterResult) {
    center.getNotificationSettings { s in
      let answer = s.authorizationStatus == .notDetermined ? "ask" : s.authorizationStatus == .denied ? "denied" : "granted"
      DispatchQueue.main.async { result(answer) }
    }
  }

  private func share(_ text: String) {
    let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    guard var top = window?.rootViewController else { return }
    while let next = top.presentedViewController { top = next }
    let sheet = UIActivityViewController(activityItems: [text], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = top.view  // iPad needs to know where to point
    sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 80, width: 1, height: 1)
    top.present(sheet, animated: true)
  }

  // MARK: reminders

  private func takeDown(_ which: @escaping (String) -> Bool) {
    center.getDeliveredNotifications { all in
      self.center.removeDeliveredNotifications(withIdentifiers: all.map(\.request.identifier).filter(which))
    }
  }

  private func clear() {
    state = nil
    center.removeAllPendingNotificationRequests()
    center.removeAllDeliveredNotifications()
    BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Phone.task)
  }

  /// Sets the reminders again from scratch, so a meeting that moved or was called off leaves nothing behind.
  private func plan() {
    center.removeAllPendingNotificationRequests()
    guard let s = state, let meetings = s["meetings"] as? [[String: Any]] else { return }
    let lead = (s["lead"] as? Int ?? 30) * 60, now = Date()
    var valid = Set<String>()
    let clock = DateFormatter()
    clock.locale = Locale(identifier: "en_US_POSIX")
    clock.dateFormat = "h:mm a"  // as the app writes it
    for m in meetings {
      guard lead > 0, let id = m["id"] as? String, let title = m["title"] as? String, let ms = m["starts"] as? Double else { continue }
      let starts = Date(timeIntervalSince1970: ms / 1000), place = m["where"] as? String ?? "", bring = m["bring"] as? [String] ?? []
      let when = [clock.string(from: starts), place].filter { !$0.isEmpty }.joined(separator: ", ")
      let list = bring.isEmpty ? "" : "Bring: " + bring.joined(separator: ", ")
      let reminders: [(name: String, at: Date, heading: String, lines: [String])] = [
        ("soon", starts.addingTimeInterval(-Double(lead)), "In \(lead == 3600 ? "1 hour" : "\(lead / 60) minutes")", [when, list]),
        ("now", starts, "Starting now", [place, list]),
      ]
      for r in reminders {
        let key = "meeting:\(id):\(Int(ms)):\(r.name)"
        valid.insert(key)
        guard r.at > now else { continue }
        let c = content(title, r.lines.filter { !$0.isEmpty }.joined(separator: "\n"), "meeting", id)
        c.subtitle = r.heading
        c.threadIdentifier = id
        center.add(UNNotificationRequest(identifier: key, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: r.at.timeIntervalSince(now), repeats: false)))
      }
    }
    takeDown { $0.hasPrefix("meeting:") && !valid.contains($0) }
  }

  private func content(_ title: String, _ body: String, _ kind: String, _ ref: String?) -> UNMutableNotificationContent {
    let c = UNMutableNotificationContent()
    c.title = title
    c.body = body
    c.sound = .default
    c.userInfo = ["kind": kind, "ref": ref ?? ""]
    return c
  }

  // MARK: news

  private func askForNextCheck() {
    let r = BGAppRefreshTaskRequest(identifier: Phone.task)
    r.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
    try? BGTaskScheduler.shared.submit(r)
  }

  /// Asks the server what is new, with a key that can only read news. False if it could not be reached.
  @MainActor private func check() async -> Bool {
    guard let s = state, let token = s["token"] as? String, let base = s["url"] as? String, let key = s["key"] as? String,
      let url = URL(string: base + "/rest/v1/rpc/news")
    else { return true }
    let since = s["lastNote"] as? Int ?? 0
    var r = URLRequest(url: url, timeoutInterval: 15)
    r.httpMethod = "POST"
    r.setValue(key, forHTTPHeaderField: "apikey")
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    r.httpBody = try? JSONSerialization.data(withJSONObject: ["p_token": token, "p_since": since])
    guard let (data, response) = try? await URLSession.shared.data(for: r), (response as? HTTPURLResponse)?.statusCode == 200,
      let answer = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
    else { return false }
    guard var now = state, now["token"] as? String == token else { return true }  // signed out while this was on its way
    // The server no longer knows this phone: the password was changed, or the account is gone.
    if answer is NSNull { clear(); return true }
    guard let news = answer as? [String: Any] else { return false }
    now["meetings"] = news["meetings"]
    now["lastNote"] = max(since, news["last"] as? Int ?? 0)
    state = now
    if UIApplication.shared.applicationState != .active {
      for n in news["notes"] as? [[String: Any]] ?? [] {
        guard let id = n["id"] as? Int, let title = n["title"] as? String, let kind = n["kind"] as? String else { continue }
        try? await center.add(UNNotificationRequest(identifier: "note:\(id)", content: content(title, n["body"] as? String ?? "", kind, n["ref"] as? String), trigger: nil))
      }
    }
    plan()
    return true
  }

  // MARK: UNUserNotificationCenterDelegate

  func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions {
    [.banner, .list, .sound]
  }

  @MainActor func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
    let info = r.notification.request.content.userInfo
    guard let kind = info["kind"] as? String, let ref = info["ref"] as? String, !ref.isEmpty else { return }
    let target = ["kind": kind, "ref": ref]
    if ready { channel?.invokeMethod("tapped", arguments: target) } else { launchedBy = target }
  }
}

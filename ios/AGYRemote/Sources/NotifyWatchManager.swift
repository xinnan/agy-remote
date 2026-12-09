import BackgroundTasks
import Foundation
import UIKit
import UserNotifications

final class NotifyWatchManager: NSObject, UNUserNotificationCenterDelegate, URLSessionDataDelegate {
    static let shared = NotifyWatchManager()

    private static let idleGraceSeconds: TimeInterval = 10 * 60
    private static let maxConsecutiveFails = 40
    private static let maxReplayAgeSec: Double = 900.0
    private static let backoffs: [TimeInterval] = [3, 5, 10, 15]
    private static let uuidRegex = try? NSRegularExpression(
        pattern: "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
    )

    // Main-thread observable state
    var appInForeground: Bool = false
    var currentForegroundConvId: String = ""
    var userStoppedExplicitly: Bool = false
    private(set) var isRunning: Bool = false
    private(set) var notificationGranted: Bool = false

    var onOpenConversation: ((String) -> Void)?
    var onStatusChanged: (() -> Void)?

    // Serial queue owning all SSE stream & cursor state
    private let sseQueue = DispatchQueue(label: "dev.agyremote.notify.sse")
    private lazy var sseSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 35
        cfg.timeoutIntervalForResource = 24 * 60 * 60
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpShouldSetCookies = false
        let opQueue = OperationQueue()
        opQueue.maxConcurrentOperationCount = 1
        opQueue.underlyingQueue = sseQueue
        return URLSession(configuration: cfg, delegate: self, delegateQueue: opQueue)
    }()

    private var activeTask: URLSessionDataTask?
    private var reconnectWorkItem: DispatchWorkItem?
    private var idleStopWorkItem: DispatchWorkItem?
    private var stopRequested: Bool = true
    private var reconnectRequested: Bool = false
    private var consecutiveFails: Int = 0
    private var lastRunningCount: Int = 0
    private var lastWaitingCount: Int = 0
    private var activeOrigin: String = ""
    private var lastEventId: Int64 = 0

    // Incremental SSE line parser state (owned by sseQueue)
    private var lineBuffer = Data()
    private var currentEventName: String = "message"
    private var currentEventId: String = ""
    private var currentDataLines: [String] = []

    // iOS background grace window & BGAppRefreshTask
    private var backgroundTaskId: UIBackgroundTaskIdentifier = .invalid
    private var bgTaskRegistered: Bool = false

    private static var bgRefreshTaskIdentifier: String? {
        guard let ids = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String],
              let first = ids.first,
              !first.isEmpty else {
            return nil
        }
        return first
    }

    private override init() {
        super.init()
    }

    // MARK: - Notification Authorization

    func refreshAuthorizationStatus(completion: ((Bool) -> Void)? = nil) {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            let granted = settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional
                || settings.authorizationStatus == .ephemeral
            DispatchQueue.main.async {
                guard let self else { return }
                let changed = self.notificationGranted != granted
                self.notificationGranted = granted
                if changed {
                    self.onStatusChanged?()
                }
                completion?(granted)
            }
        }
    }

    func requestAuthorization(completion: @escaping (Bool, UNAuthorizationStatus) -> Void) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                DispatchQueue.main.async {
                    self?.notificationGranted = true
                    self?.onStatusChanged?()
                    completion(true, settings.authorizationStatus)
                }
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                    DispatchQueue.main.async {
                        self?.notificationGranted = granted
                        self?.onStatusChanged?()
                        completion(granted, granted ? .authorized : .denied)
                    }
                }
            case .denied:
                DispatchQueue.main.async {
                    self?.notificationGranted = false
                    self?.onStatusChanged?()
                    completion(false, .denied)
                }
            @unknown default:
                DispatchQueue.main.async {
                    self?.notificationGranted = false
                    self?.onStatusChanged?()
                    completion(false, settings.authorizationStatus)
                }
            }
        }
    }

    // MARK: - Clear Notifications

    func clearAllAlertNotifications() {
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.setBadgeCount(0, withCompletionHandler: nil)
    }

    func clearConversationNotifications(cid: String) {
        let clean = cid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let ids = [
            notificationIdentifier(type: "turn_done", cid: clean),
            notificationIdentifier(type: "waiting_input", cid: clean),
            notificationIdentifier(type: "turn_error", cid: clean)
        ]
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    // MARK: - Lifecycle Control

    func startWatching(hintActiveCount: Int) {
        guard BoardConfig.isConfigured() else { return }
        DispatchQueue.main.async {
            self.userStoppedExplicitly = false
        }

        sseQueue.async { [weak self] in
            guard let self else { return }
            self.reloadOriginCursorLocked()
            if self.activeOrigin.isEmpty {
                self.stopWatchingLocked(notifyMain: true)
                return
            }

            let hint = max(0, hintActiveCount)
            if hint > 0 && self.lastRunningCount == 0 && self.lastWaitingCount == 0 {
                self.lastRunningCount = hint
            }

            let wasStopped = self.stopRequested
            self.stopRequested = false
            self.updateRunningState(true)

            self.cancelIdleTimerLocked()
            if self.lastRunningCount == 0 && self.lastWaitingCount == 0 {
                self.scheduleIdleTimerLocked()
            }

            if wasStopped || (self.activeTask == nil && self.reconnectWorkItem == nil) {
                self.consecutiveFails = 0
                self.connectSseLocked()
            }
        }
    }

    func stopWatching(explicit: Bool = true) {
        if explicit {
            DispatchQueue.main.async {
                self.userStoppedExplicitly = true
            }
        }
        sseQueue.async { [weak self] in
            self?.stopWatchingLocked(notifyMain: true)
        }
        endBackgroundGraceTask()
    }

    func triggerReconnect() {
        sseQueue.async { [weak self] in
            guard let self, !self.stopRequested else { return }
            self.reconnectRequested = true
            self.reconnectWorkItem?.cancel()
            self.reconnectWorkItem = nil
            if let task = self.activeTask {
                task.cancel()
            } else {
                self.reconnectRequested = false
                self.consecutiveFails = 0
                self.connectSseLocked()
            }
        }
    }

    func notifyConfigChanged() {
        sseQueue.async { [weak self] in
            guard let self else { return }
            self.reloadOriginCursorLocked()
            if self.activeOrigin.isEmpty {
                self.stopWatchingLocked(notifyMain: true)
                return
            }
            guard !self.stopRequested else { return }
            self.reconnectRequested = true
            self.reconnectWorkItem?.cancel()
            self.reconnectWorkItem = nil
            if let task = self.activeTask {
                task.cancel()
            } else {
                self.reconnectRequested = false
                self.consecutiveFails = 0
                self.connectSseLocked()
            }
        }
    }

    // MARK: - Background Grace Window & BGAppRefreshTask

    func registerBackgroundTasks() {
        guard !bgTaskRegistered, let id = Self.bgRefreshTaskIdentifier else { return }
        bgTaskRegistered = true
        _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { [weak self] task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            self?.handleBackgroundRefresh(task: refreshTask)
        }
    }

    func onEnterBackground() {
        guard BoardConfig.isConfigured(), notificationGranted, !userStoppedExplicitly else {
            return
        }
        startWatching(hintActiveCount: 0)
        beginBackgroundGraceTask()
        scheduleBackgroundRefreshIfNeeded()
    }

    func onEnterForeground() {
        endBackgroundGraceTask()
    }

    private func beginBackgroundGraceTask() {
        DispatchQueue.main.async {
            if self.backgroundTaskId != .invalid {
                return
            }
            self.backgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "AGYRemoteNotifySSE") { [weak self] in
                self?.endBackgroundGraceTask()
            }
        }
    }

    private func endBackgroundGraceTask() {
        DispatchQueue.main.async {
            guard self.backgroundTaskId != .invalid else { return }
            let id = self.backgroundTaskId
            self.backgroundTaskId = .invalid
            UIApplication.shared.endBackgroundTask(id)
        }
    }

    func scheduleBackgroundRefreshIfNeeded() {
        guard let id = Self.bgRefreshTaskIdentifier,
              BoardConfig.isConfigured(),
              notificationGranted,
              !userStoppedExplicitly else {
            return
        }
        let req = BGAppRefreshTaskRequest(identifier: id)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    private func handleBackgroundRefresh(task: BGAppRefreshTask) {
        scheduleBackgroundRefreshIfNeeded()

        let origin = BoardConfig.getOrigin()
        let token = BoardConfig.getToken()
        guard !origin.isEmpty else {
            task.setTaskCompleted(success: true)
            return
        }

        sseQueue.async { [weak self] in
            guard let self else {
                task.setTaskCompleted(success: false)
                return
            }
            if origin != self.activeOrigin {
                self.reloadOriginCursorLocked()
            }
            let since = self.lastEventId
            guard let url = URL(string: "\(origin)/api/notifications/recent?since=\(since)&limit=20") else {
                task.setTaskCompleted(success: false)
                return
            }

            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
            req.httpMethod = "GET"
            if !token.isEmpty {
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }

            let fetchTask = URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
                guard let self else {
                    task.setTaskCompleted(success: false)
                    return
                }
                guard error == nil,
                      let http = response as? HTTPURLResponse,
                      http.statusCode == 200,
                      let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    task.setTaskCompleted(success: false)
                    return
                }

                self.sseQueue.async {
                    let latest = Self.int64Value(json["latest_id"])
                    if self.lastEventId > latest {
                        self.resetLastEventIdLocked(latest)
                    } else if self.lastEventId == 0 && latest > 0 {
                        self.persistLastEventIdLocked(latest)
                    }
                    if let events = json["events"] as? [[String: Any]] {
                        for ev in events {
                            let eid = Self.int64Value(ev["id"])
                            if eid > 0 {
                                if eid <= self.lastEventId { continue }
                                self.persistLastEventIdLocked(eid)
                            }
                            self.dispatchAlertNotification(ev)
                        }
                    }
                    task.setTaskCompleted(success: true)
                }
            }

            task.expirationHandler = {
                fetchTask.cancel()
            }
            fetchTask.resume()
        }
    }

    // MARK: - SSE Loop (sseQueue only)

    private func updateRunningState(_ running: Bool) {
        DispatchQueue.main.async {
            let changed = self.isRunning != running
            self.isRunning = running
            if changed {
                self.onStatusChanged?()
            }
        }
    }

    private func reloadOriginCursorLocked() {
        activeOrigin = BoardConfig.getOrigin()
        if activeOrigin.isEmpty {
            lastEventId = 0
            return
        }
        let stored = UserDefaults.standard.object(forKey: BoardConfig.eventIdKeyForOrigin(activeOrigin)) as? NSNumber
        lastEventId = max(0, stored?.int64Value ?? 0)
    }

    private func persistLastEventIdLocked(_ id: Int64) {
        guard id > lastEventId else { return }
        resetLastEventIdLocked(id)
    }

    private func resetLastEventIdLocked(_ id: Int64) {
        lastEventId = max(0, id)
        guard !activeOrigin.isEmpty else { return }
        UserDefaults.standard.set(NSNumber(value: lastEventId), forKey: BoardConfig.eventIdKeyForOrigin(activeOrigin))
    }

    private func cancelIdleTimerLocked() {
        idleStopWorkItem?.cancel()
        idleStopWorkItem = nil
    }

    private func scheduleIdleTimerLocked() {
        cancelIdleTimerLocked()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if !self.stopRequested && self.lastRunningCount == 0 && self.lastWaitingCount == 0 {
                self.stopWatchingLocked(notifyMain: true)
            }
        }
        idleStopWorkItem = item
        sseQueue.asyncAfter(deadline: .now() + Self.idleGraceSeconds, execute: item)
    }

    private func stopWatchingLocked(notifyMain: Bool) {
        stopRequested = true
        reconnectRequested = false
        reconnectWorkItem?.cancel()
        reconnectWorkItem = nil
        cancelIdleTimerLocked()
        activeTask?.cancel()
        activeTask = nil
        resetParserBufferLocked()
        if notifyMain {
            updateRunningState(false)
        }
    }

    private func resetParserBufferLocked() {
        lineBuffer.removeAll(keepingCapacity: false)
        currentEventName = "message"
        currentEventId = ""
        currentDataLines.removeAll(keepingCapacity: false)
    }

    private func connectSseLocked() {
        guard !stopRequested else { return }
        let origin = BoardConfig.getOrigin()
        let token = BoardConfig.getToken()
        if origin.isEmpty {
            stopWatchingLocked(notifyMain: true)
            return
        }
        if origin != activeOrigin {
            reloadOriginCursorLocked()
        }

        guard let url = URL(string: "\(origin)/api/notifications/stream?since=\(lastEventId)") else {
            stopWatchingLocked(notifyMain: true)
            return
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 35)
        request.httpMethod = "GET"
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        resetParserBufferLocked()
        let task = sseSession.dataTask(with: request)
        activeTask = task
        task.resume()
    }

    private func scheduleReconnectLocked(delay: TimeInterval) {
        guard !stopRequested else { return }
        reconnectWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.reconnectWorkItem = nil
            self.connectSseLocked()
        }
        reconnectWorkItem = item
        sseQueue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    // MARK: - URLSessionDataDelegate (runs on sseQueue)

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard dataTask === activeTask, !stopRequested else {
            completionHandler(.cancel)
            return
        }
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.cancel)
            return
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            stopWatchingLocked(notifyMain: true)
            completionHandler(.cancel)
            return
        }
        if http.statusCode != 200 {
            completionHandler(.cancel)
            return
        }
        consecutiveFails = 0
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard dataTask === activeTask, !stopRequested else { return }
        lineBuffer.append(data)
        while let newlineIdx = lineBuffer.firstIndex(of: 0x0A) {
            var lineData = lineBuffer[lineBuffer.startIndex..<newlineIdx]
            lineBuffer.removeSubrange(lineBuffer.startIndex...newlineIdx)
            if lineData.last == 0x0D {
                lineData = lineData.dropLast()
            }
            let line = String(data: lineData, encoding: .utf8) ?? ""
            processSseLineLocked(line)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard task === activeTask else { return }
        activeTask = nil
        resetParserBufferLocked()

        guard !stopRequested else { return }

        if reconnectRequested {
            reconnectRequested = false
            consecutiveFails = 0
            scheduleReconnectLocked(delay: 1.5)
            return
        }

        consecutiveFails += 1
        if consecutiveFails >= Self.maxConsecutiveFails {
            stopWatchingLocked(notifyMain: true)
            return
        }

        let idx = max(0, min(consecutiveFails - 1, Self.backoffs.count - 1))
        scheduleReconnectLocked(delay: Self.backoffs[idx])
    }

    private func processSseLineLocked(_ line: String) {
        if line.isEmpty {
            if !currentDataLines.isEmpty {
                let joined = currentDataLines.joined(separator: "\n")
                handleSseEventLocked(eventName: currentEventName, eventIdRaw: currentEventId, dataJson: joined)
            }
            currentEventName = "message"
            currentEventId = ""
            currentDataLines.removeAll(keepingCapacity: true)
            return
        }
        if line.hasPrefix(":") {
            return
        }
        if line.hasPrefix("event:") {
            currentEventName = String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("id:") {
            currentEventId = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("data:") {
            currentDataLines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
        }
    }

    private func handleSseEventLocked(eventName: String, eventIdRaw: String, dataJson: String) {
        guard !stopRequested,
              let data = dataJson.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }

        if eventName == "connected" {
            let latest = Self.int64Value(obj["latest_id"])
            if lastEventId > latest {
                resetLastEventIdLocked(latest)
            } else if lastEventId == 0 && latest > 0 {
                persistLastEventIdLocked(latest)
            }
            if let ws = obj["watch_state"] as? [String: Any] {
                applyWatchStateLocked(
                    runningCount: Self.intValue(ws["running_count"]),
                    waitingCount: Self.intValue(ws["waiting_count"])
                )
            }
            return
        }

        if eventName == "watch_state" {
            applyWatchStateLocked(
                runningCount: Self.intValue(obj["running_count"]),
                waitingCount: Self.intValue(obj["waiting_count"])
            )
            return
        }

        if eventName == "notification" {
            var eid = Self.int64Value(obj["id"])
            if eid <= 0, let parsed = Int64(eventIdRaw) {
                eid = parsed
            }
            if eid > 0 {
                if eid <= lastEventId {
                    return
                }
                persistLastEventIdLocked(eid)
            }
            dispatchAlertNotification(obj)
        }
    }

    private func applyWatchStateLocked(runningCount: Int, waitingCount: Int) {
        lastRunningCount = max(0, runningCount)
        lastWaitingCount = max(0, waitingCount)
        cancelIdleTimerLocked()
        if lastRunningCount == 0 && lastWaitingCount == 0 {
            scheduleIdleTimerLocked()
        }
    }

    // MARK: - Local Notification Dispatch

    private func dispatchAlertNotification(_ ev: [String: Any]) {
        let cid = (ev["conversation_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let type = (ev["type"] as? String ?? "turn_done").trimmingCharacters(in: .whitespacesAndNewlines)
        let silent = Self.boolValue(ev["silent"])
        let evTs = Self.doubleValue(ev["ts"])
        let nowSec = Date().timeIntervalSince1970
        if evTs > 0 && (nowSec - evTs) > Self.maxReplayAgeSec {
            return
        }

        var headline = (ev["headline"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if headline.isEmpty {
            headline = "AGY Remote 提醒"
        }

        var body = (ev["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let projectName = (ev["project_name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !projectName.isEmpty && !body.contains(projectName) {
            body = "[\(projectName)] \(body)"
        }
        if body.isEmpty {
            let fallbackTitle = (ev["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            body = fallbackTitle.isEmpty ? "点击查看会话详情" : fallbackTitle
        }

        DispatchQueue.main.async {
            if self.appInForeground && !cid.isEmpty && cid == self.currentForegroundConvId {
                return
            }

            let content = UNMutableNotificationContent()
            content.title = headline
            content.body = body
            content.sound = silent ? nil : .default
            content.threadIdentifier = cid.isEmpty ? "agy_msg_alerts" : "agy_conv_\(cid)"
            content.userInfo = [
                "conversation_id": cid,
                "type": type,
                "silent": silent
            ]

            let identifier = self.notificationIdentifier(type: type, cid: cid)
            let req = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
        }
    }

    private func notificationIdentifier(type: String, cid: String) -> String {
        let bucket: String
        switch type {
        case "waiting_input":
            bucket = "waiting"
        case "turn_error":
            bucket = "error"
        default:
            bucket = "done"
        }
        let suffix = cid.isEmpty ? UUID().uuidString : cid
        return "agy_alert_\(bucket)_\(suffix)"
    }

    // MARK: - UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let info = notification.request.content.userInfo
        let cid = (info["conversation_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let silent = Self.boolValue(info["silent"])

        if appInForeground && !cid.isEmpty && cid == currentForegroundConvId {
            completionHandler([])
            return
        }
        if silent {
            completionHandler([.banner, .list])
        } else {
            completionHandler([.banner, .list, .sound])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let cid = (info["conversation_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !cid.isEmpty && Self.isValidUUID(cid) {
            DispatchQueue.main.async {
                self.onOpenConversation?(cid)
            }
        }
        completionHandler()
    }

    // MARK: - Helpers

    private static func isValidUUID(_ value: String) -> Bool {
        guard let regex = uuidRegex else { return false }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return regex.firstMatch(in: value, options: [], range: range) != nil
    }

    private static func int64Value(_ any: Any?) -> Int64 {
        if let v = any as? Int64 { return v }
        if let v = any as? Int { return Int64(v) }
        if let v = any as? NSNumber { return v.int64Value }
        if let s = any as? String, let v = Int64(s) { return v }
        return 0
    }

    private static func intValue(_ any: Any?) -> Int {
        if let v = any as? Int { return v }
        if let v = any as? NSNumber { return v.intValue }
        if let s = any as? String, let v = Int(s) { return v }
        return 0
    }

    private static func doubleValue(_ any: Any?) -> Double {
        if let v = any as? Double { return v }
        if let v = any as? NSNumber { return v.doubleValue }
        if let s = any as? String, let v = Double(s) { return v }
        return 0.0
    }

    private static func boolValue(_ any: Any?) -> Bool {
        if let v = any as? Bool { return v }
        if let v = any as? NSNumber { return v.boolValue }
        return false
    }
}

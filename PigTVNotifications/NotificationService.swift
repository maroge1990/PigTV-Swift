import UIKit
import UserNotifications

/// C-AD: a game's alert arrives with both sides' crests (`pigtv.badges`, public ESPN addresses) and `mutable-content`;
/// this draws them side by side as the alert's picture (design board 3, B). If they can't be had in time the words
/// arrive alone. Only ESPN's own picture host is ever asked: nothing of the server or the account goes with the request.
final class NotificationService: UNNotificationServiceExtension, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: ((UNNotificationContent) -> Void)?
    private var content: UNMutableNotificationContent?
    private var task: Task<Void, Never>?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else {
            return contentHandler(request.content)
        }
        lock.withLock {
            handler = contentHandler
            self.content = content
        }
        let addresses = Self.badges(request.content.userInfo)
        guard addresses.count == 2 else { return finish(nil) }
        let identifier = request.identifier
        task = Task { [weak self] in
            let picture = await Self.picture(addresses, identifier: identifier)
            self?.finish(picture)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        task?.cancel()
        finish(nil)
    }

    /// Delivers once, with the picture when there is one.
    private func finish(_ picture: URL?) {
        lock.lock()
        let deliver = handler, content = content
        handler = nil
        self.content = nil
        lock.unlock()
        guard let deliver, let content else { return }
        if let picture, let attachment = try? UNNotificationAttachment(identifier: "badges", url: picture) {
            content.attachments = [attachment]
        }
        deliver(content)
    }

    static func badges(_ userInfo: [AnyHashable: Any]) -> [URL] {
        guard let pigtv = userInfo["pigtv"] as? [String: Any], let listed = pigtv["badges"] as? [String] else { return [] }
        return listed.compactMap(URL.init(string:)).filter { $0.scheme == "https" && $0.host() == "a.espncdn.com" }
    }

    private static func picture(_ addresses: [URL], identifier: String) async -> URL? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        async let first = image(addresses[0], session)
        async let second = image(addresses[1], session)
        guard let left = await first, let right = await second, let data = drawn(left, right) else { return nil }
        let file = URL.temporaryDirectory.appending(path: "badges-\(UUID().uuidString).png")
        return (try? data.write(to: file)) == nil ? nil : file
    }

    private static func image(_ address: URL, _ session: URLSession) async -> UIImage? {
        guard let (data, response) = try? await session.data(from: address),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 2_000_000 else { return nil }
        return UIImage(data: data)
    }

    /// Square, since the alert's picture is shown square: the two crests beside each other, each in its own half.
    static func drawn(_ left: UIImage, _ right: UIImage) -> Data? {
        let side: CGFloat = 240
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { _ in
            for (index, image) in [left, right].enumerated() {
                let half = side / 2
                let room = CGRect(x: CGFloat(index) * half + 3, y: 0, width: half - 6, height: side)
                guard image.size.width > 0, image.size.height > 0 else { continue }
                let scale = min(room.width / image.size.width, room.height / image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: CGRect(x: room.midX - size.width / 2, y: room.midY - size.height / 2,
                                      width: size.width, height: size.height))
            }
        }
    }
}

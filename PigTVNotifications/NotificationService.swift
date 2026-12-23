import ImageIO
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
        lock.withLock {
            guard handler != nil else { return } // out of time already: nothing to fetch for
            task = Task { [weak self] in
                let picture = await Self.picture(addresses)
                // Made before the lock is taken, so the expiry never waits on it.
                let badges = picture.flatMap { try? UNNotificationAttachment(identifier: "badges", url: $0) }
                if badges == nil, let picture { try? FileManager.default.removeItem(at: picture) }
                self?.finish(badges)
            }
        }
    }

    override func serviceExtensionTimeWillExpire() {
        finish(nil) // first, so a fetch not yet started never starts
        lock.withLock { task }?.cancel()
    }

    /// Delivers once: whichever of the expiry and the picture comes first.
    private func finish(_ badges: UNNotificationAttachment?) {
        let (deliver, content) = lock.withLock {
            defer { handler = nil; self.content = nil }
            return (handler, self.content)
        }
        guard let deliver, let content else { return }
        if let badges { content.attachments = [badges] }
        deliver(content)
    }

    static func badges(_ userInfo: [AnyHashable: Any]) -> [URL] {
        guard let pigtv = userInfo["pigtv"] as? [String: Any], let listed = pigtv["badges"] as? [String] else { return [] }
        return listed.compactMap(URL.init(string:)).filter { $0.scheme == "https" && $0.host() == "a.espncdn.com" }
    }

    /// A crest is a few tens of kilobytes; anything near this is not one.
    static let largest = 1_000_000

    private static func picture(_ addresses: [URL]) async -> URL? {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 15
        let session = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        async let first = image(addresses[0], session)
        async let second = image(addresses[1], session)
        guard let left = await first, let right = await second, let data = drawn(left, right) else { return nil }
        let file = URL.temporaryDirectory.appending(path: "badges-\(UUID().uuidString).png")
        return (try? data.write(to: file)) == nil ? nil : file
    }

    /// Stops reading at `largest`, and draws from a small copy, so a huge picture is never held whole.
    private static func image(_ address: URL, _ session: URLSession) async -> UIImage? {
        guard let (bytes, response) = try? await session.bytes(from: address),
              (response as? HTTPURLResponse)?.statusCode == 200,
              response.expectedContentLength <= Int64(largest) else { return nil }
        var data = Data()
        do {
            for try await byte in bytes {
                guard data.count < largest else { return nil }
                data.append(byte)
            }
        } catch { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 240]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: small)
    }

    /// Only ESPN's picture host is asked: an answer that sends elsewhere is not followed.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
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

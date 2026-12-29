import Foundation
import CryptoKit

public struct FileContentFingerprint: Equatable, Sendable {
    public let size: Int
    public let sha256Hex: String

    public init(data: Data) {
        self.size = data.count
        let digest = SHA256.hash(data: data)
        self.sha256Hex = digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func fromFile(at url: URL) -> FileContentFingerprint? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return FileContentFingerprint(data: data)
    }
}

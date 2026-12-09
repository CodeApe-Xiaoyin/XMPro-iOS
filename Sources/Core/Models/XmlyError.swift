import Foundation

public struct XmlyError: Error, LocalizedError, Equatable {
    public let code: String
    public let message: String
    public let retryAfter: TimeInterval?
    public let definitive: Bool

    public init(
        _ code: String,
        _ message: String,
        retryAfter: TimeInterval? = nil,
        definitive: Bool = false
    ) {
        self.code = code
        self.message = message
        self.retryAfter = retryAfter
        self.definitive = definitive
    }

    public var errorDescription: String? { message }
}

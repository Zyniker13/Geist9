/// Errors thrown by the Deflate library.
public enum DeflateError: Error, Equatable {
    /// The operation is not implemented yet (used during early milestones).
    case notImplemented
    /// The input is not a valid stream of the given kind.
    case malformed(String)
    /// A configured limit (output size or output-to-input ratio) was exceeded.
    case limitExceeded(String)
}

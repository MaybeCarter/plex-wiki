import Foundation
import Synchronization

/// The most recent output from a child process's pipe, appended to from the
/// pipe's reading thread and read from anywhere.
final class OutputTail: Sendable {
    private let limit: Int
    private let data = Mutex(Data())

    init(limit: Int) {
        self.limit = limit
    }

    func append(_ chunk: Data) {
        data.withLock { data in
            data.append(chunk)
            if data.count > limit {
                data.removeFirst(data.count - limit)
            }
        }
    }

    var text: String {
        data.withLock { String(decoding: $0, as: UTF8.self) }
    }
}

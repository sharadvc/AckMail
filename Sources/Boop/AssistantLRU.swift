import Foundation

/// Small bounded in-memory cache. The owner supplies synchronization.
struct AssistantLRU<Key: Hashable, Value> {
    let capacity: Int
    private var values: [Key: Value] = [:]
    private var recency: [Key] = []
    init(capacity: Int) { self.capacity = max(0, capacity) }
    mutating func value(for key: Key) -> Value? {
        guard let value = values[key] else { return nil }
        recency.removeAll { $0 == key }; recency.append(key)
        return value
    }
    mutating func insert(_ value: Value, for key: Key) {
        guard capacity > 0 else { return }
        values[key] = value
        recency.removeAll { $0 == key }; recency.append(key)
        while values.count > capacity { values.removeValue(forKey: recency.removeFirst()) }
    }
}

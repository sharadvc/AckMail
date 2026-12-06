import Foundation
@main struct Main {
    static func main() {
        var cache = AssistantLRU<Int, String>(capacity: 2)
        cache.insert("one", for: 1); cache.insert("two", for: 2)
        precondition(cache.value(for: 1) == "one")
        cache.insert("three", for: 3)
        precondition(cache.value(for: 2) == nil && cache.value(for: 1) == "one")
        cache.insert("updated", for: 1); cache.insert("four", for: 4)
        precondition(cache.value(for: 3) == nil && cache.value(for: 1) == "updated")
        var empty = AssistantLRU<Int, Int>(capacity: 0); empty.insert(1, for: 1)
        precondition(empty.value(for: 1) == nil)
        var lru = AssistantLRU<Int, Int>(capacity: 64)
        var legacy: [Int: Int] = [:]
        for key in 0..<64 { lru.insert(key, for: key); legacy[key] = key }
        _ = lru.value(for: 0)
        lru.insert(64, for: 64)
        if legacy.count >= 64 { legacy.removeAll() }; legacy[64] = 64
        let reuse = [0] + Array(2..<64)
        let legacyMisses = reuse.filter { legacy[$0] == nil }.count
        let lruMisses = reuse.filter { lru.value(for: $0) == nil }.count
        precondition(legacyMisses == 63 && lruMisses == 0)
        print("Deterministic cache churn: repeat misses legacy=\(legacyMisses), LRU=\(lruMisses) (63 reused keys; no inference timing claim)")
        var routing = AssistantRoundRouting(enabled: true)
        precondition(routing.useSmall)
        routing.observe(readOnly: true); precondition(routing.useSmall)
        routing.observe(readOnly: false); precondition(!routing.useSmall)
        routing.observe(readOnly: true); precondition(routing.useSmall)
        routing.escalate(); precondition(!routing.useSmall)
        routing.observe(readOnly: true); precondition(!routing.useSmall)
        precondition(!AssistantRoundRouting(enabled: false).useSmall)
        print("LRU eviction/update/zero-capacity and routing/escalation policy passed")
    }
}

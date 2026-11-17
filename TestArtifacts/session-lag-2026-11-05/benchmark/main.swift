import Foundation
let boundary = (0..<100).map { (43.9 + Double($0) * 0.00001, -78.8 + Double($0) * 0.00001) }
@inline(never) func makeKey() -> String {
    "campaign|1|2|3|" + boundary.map { "\($0.0),\($0.1)" }.joined(separator: "|")
}
let homes = 10_000
var checksum = 0
let start = ProcessInfo.processInfo.systemUptime
for _ in 0..<homes { checksum += makeKey().utf8.count }
let uncached = ProcessInfo.processInfo.systemUptime - start
let cache = SessionMapPreparationCache()
let next = ProcessInfo.processInfo.systemUptime
cache.withSnapshot {
    for _ in 0..<homes {
        let key: String = cache.value(for: "stableGeometryCacheKey", compute: makeKey)
        checksum += key.utf8.count
    }
}
let cached = ProcessInfo.processInfo.systemUptime - next
print("Synthetic cache-key benchmark: \(homes) home lookups, 100 boundary points, optimized host Swift")
print("before_ms=\(uncached * 1000) after_ms=\(cached * 1000) checksum=\(checksum)")

var calls = 0
cache.withSnapshot {
    for _ in 0..<2 {
        let v: String? = cache.value(for: "optional") { calls += 1; return "value" }
        precondition(v == "value")
        let n: String? = cache.value(for: "nil") { calls += 1; return nil }
        precondition(n == nil)
    }
}
precondition(calls == 2)
print("Optional-value cache checks passed")

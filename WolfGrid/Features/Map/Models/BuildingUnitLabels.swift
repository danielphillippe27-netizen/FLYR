import Foundation

/// Unit labels remain part of the formatted address so offline sync and the
/// server's unit-aware address identity keep each door separate.
enum BuildingUnitLabels {
    static func cardPreferenceKey(campaignId: String, buildingId: String) -> String {
        "multiUnitCard.\(campaignId.lowercased()).\(buildingId.lowercased())"
    }

    static let maximumBatchSize = 200
    static func single(_ text: String) throws -> [String] {
        let labels = try custom(text)
        guard labels.count <= 1 else {
            throw ValidationError("Enter one unit at a time.")
        }
        return labels
    }
    private static let unitPattern = #"(?i)(?:\b(?:unit|apt|apartment|suite|ste)\s+|#\s*)([a-z0-9-]+)\b"#

    private static let unitRegex = try? NSRegularExpression(pattern: unitPattern)

    static func unit(in address: String) -> String? {
        guard let match = unitRegex?.firstMatch(in: address, range: NSRange(address.startIndex..., in: address)),
              let range = Range(match.range(at: 1), in: address) else { return nil }
        return String(address[range]).uppercased()
    }

    static func baseAddress(_ address: String) -> String {
        address.replacingOccurrences(of: unitPattern, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+,"#, with: ",", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",")))
    }

    static func formattedAddress(base: String, unit: String) -> String {
        let parts = baseAddress(base).split(separator: ",", maxSplits: 1).map(String.init)
        let street = parts.first ?? ""
        return "\(street) Unit \(unit)" + (parts.count > 1 ? ",\(parts[1])" : "")
    }

    static func custom(_ text: String) throws -> [String] {
        let labels = text.components(separatedBy: CharacterSet(charactersIn: ",\n;"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            .filter { !$0.isEmpty }
        guard labels.allSatisfy({ $0.range(of: #"^[A-Z0-9]+(?:-[A-Z0-9]+)*$"#, options: .regularExpression) != nil && $0.count <= 20 }) else {
            throw ValidationError("Use unit labels like A, 102, PH1 or B-2.")
        }
        var seen = Set<String>()
        let unique = labels.filter { seen.insert($0).inserted }
        guard unique.count <= maximumBatchSize else { throw ValidationError("Add up to 200 units at a time.") }
        return unique
    }

    static func range(from first: String, through last: String) throws -> [String] {
        let first = first.trimmingCharacters(in: .whitespacesAndNewlines)
        let last = last.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !first.isEmpty, !last.isEmpty else { return [] }
        guard first.allSatisfy(\.isNumber), last.allSatisfy(\.isNumber),
              let start = Int(first), let end = Int(last), start >= 0, end >= start,
              end - start < maximumBatchSize else {
            throw ValidationError("Enter an increasing numeric range of up to 200 units.")
        }
        let width = first.hasPrefix("0") ? first.count : 0
        return (start...end).map { number in
            let label = String(number)
            return String(repeating: "0", count: max(0, width - label.count)) + label
        }
    }

    static func next(after label: String, excluding used: Set<String> = []) -> String? {
        var candidate = label.uppercased()
        // At most all existing labels plus one successor need to be checked.
        for _ in 0...used.count {
            guard let next = increment(candidate), next.count <= 20 else { return nil }
            if !used.contains(next) { return next }
            candidate = next
        }
        return nil
    }

    private static func increment(_ label: String) -> String? {
        if let suffix = label.range(of: #"[0-9]+$"#, options: .regularExpression) {
            var digits = Array(label[suffix])
            var carry = true
            for index in digits.indices.reversed() {
                if digits[index] == "9" { digits[index] = "0" }
                else {
                    digits[index] = Character(String(Int(String(digits[index]))! + 1))
                    carry = false
                    break
                }
            }
            if carry { digits.insert("1", at: 0) }
            return String(label[..<suffix.lowerBound]) + String(digits)
        }
        // Short letter labels advance A…Z, AA…AZ, etc. Named units like
        // BASEMENT don't have an obvious successor.
        guard (1...3).contains(label.count), label.allSatisfy({ $0 >= "A" && $0 <= "Z" }) else { return nil }
        var letters = Array(label.utf8)
        for index in letters.indices.reversed() {
            if letters[index] == 90 { letters[index] = 65 }
            else {
                letters[index] += 1
                return String(decoding: letters, as: UTF8.self)
            }
        }
        return "A" + String(decoding: letters, as: UTF8.self)
    }

    struct ValidationError: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
}

struct BuildingUnitEntry {
    private(set) var labels: [String] = []
    var text = ""
    var isSuggestion = false

    mutating func submit(existing: Set<String>) throws {
        let added = try BuildingUnitLabels.custom(text)
        guard let last = added.last else { return }
        var combined = labels
        for label in added where !combined.contains(label) { combined.append(label) }
        guard combined.count <= BuildingUnitLabels.maximumBatchSize else {
            throw BuildingUnitLabels.ValidationError("Add up to 200 units at a time.")
        }
        labels = combined
        text = BuildingUnitLabels.next(after: last, excluding: Set(combined).union(existing)) ?? ""
        isSuggestion = !text.isEmpty
    }

    mutating func remove(_ label: String) {
        labels.removeAll { $0 == label }
    }
}

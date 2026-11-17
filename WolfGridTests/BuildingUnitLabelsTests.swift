import XCTest
@testable import WolfGrid

final class BuildingUnitLabelsTests: XCTestCase {
    func testMultiUnitCardPreferenceIsScopedAndCaseInsensitive() {
        let key = BuildingUnitLabels.cardPreferenceKey(campaignId: "ABC", buildingId: "DEF")
        XCTAssertEqual(key, BuildingUnitLabels.cardPreferenceKey(campaignId: "abc", buildingId: "def"))
        XCTAssertNotEqual(key, BuildingUnitLabels.cardPreferenceKey(campaignId: "other", buildingId: "def"))
        XCTAssertNotEqual(key, BuildingUnitLabels.cardPreferenceKey(campaignId: "abc", buildingId: "other"))
    }

    func testQuickEntryOnlyAcceptsOneActualUnit() throws {
        XCTAssertEqual(try BuildingUnitLabels.single("  ph1 "), ["PH1"])
        XCTAssertEqual(try BuildingUnitLabels.single(""), [])
        XCTAssertEqual(try BuildingUnitLabels.single("098"), ["098"])
        XCTAssertThrowsError(try BuildingUnitLabels.single("110, 114"))
        XCTAssertThrowsError(try BuildingUnitLabels.single("Unit 114"))
    }
    func testCustomLabelsAcceptNumbersLettersAndPenthouses() throws {
        XCTAssertEqual(try BuildingUnitLabels.custom("a, B; 102\nPH1, B-2, basement"),
                       ["A", "B", "102", "PH1", "B-2", "BASEMENT"])
    }

    func testRepeatedLabelsAreRemovedIgnoringCase() throws {
        XCTAssertEqual(try BuildingUnitLabels.custom("a, A, 102, 102"), ["A", "102"])
    }

    func testRangePreservesLeadingZeros() throws {
        XCTAssertEqual(try BuildingUnitLabels.range(from: "001", through: "003"), ["001", "002", "003"])
        XCTAssertEqual(try BuildingUnitLabels.range(from: "101", through: "103"), ["101", "102", "103"])
    }

    func testInvalidAndOversizedBatchesCannotSave() {
        XCTAssertThrowsError(try BuildingUnitLabels.custom("Unit A, Unit B"))
        XCTAssertThrowsError(try BuildingUnitLabels.range(from: "103", through: "101"))
        XCTAssertThrowsError(try BuildingUnitLabels.range(from: "1", through: "201"))
        XCTAssertThrowsError(try BuildingUnitLabels.range(from: "A", through: "C"))
        XCTAssertThrowsError(try BuildingUnitLabels.custom((1...201).map(String.init).joined(separator: ",")))
    }

    func testFormattingKeepsUnitInStreetLineForServerIdentity() {
        let formatted = BuildingUnitLabels.formattedAddress(base: "106 Caspian Sq, Clarington, ON", unit: "102")
        XCTAssertEqual(formatted, "106 Caspian Sq Unit 102, Clarington, ON")
        XCTAssertEqual(BuildingUnitLabels.unit(in: formatted), "102")
        XCTAssertEqual(BuildingUnitLabels.baseAddress(formatted), "106 Caspian Sq, Clarington, ON")
    }

    func testAddingFromAnExistingUnitDoesNotNestUnitLabels() {
        XCTAssertEqual(BuildingUnitLabels.formattedAddress(base: "106 Caspian Sq Unit A, Clarington", unit: "B"),
                       "106 Caspian Sq Unit B, Clarington")
        XCTAssertEqual(BuildingUnitLabels.unit(in: "106 Caspian Sq #ph1"), "PH1")
        XCTAssertNil(BuildingUnitLabels.unit(in: "106 Caspian Sq"))
    }

    func testRepeatedReturnAddsLettersAndLeavesNextSuggestionUncommitted() throws {
        var entry = BuildingUnitEntry()
        entry.text = "a"
        try entry.submit(existing: [])
        XCTAssertEqual(entry.labels, ["A"])
        XCTAssertEqual(entry.text, "B")
        XCTAssertTrue(entry.isSuggestion)
        try entry.submit(existing: [])
        try entry.submit(existing: [])
        XCTAssertEqual(entry.labels, ["A", "B", "C"])
        XCTAssertEqual(entry.text, "D")
    }

    func testRepeatedReturnAddsNumbersAndAllowsSkippingAhead() throws {
        var entry = BuildingUnitEntry()
        entry.text = "101"
        try entry.submit(existing: [])
        try entry.submit(existing: [])
        XCTAssertEqual(entry.labels, ["101", "102"])
        XCTAssertEqual(entry.text, "103")
        entry.text = "201"
        entry.isSuggestion = false
        try entry.submit(existing: [])
        XCTAssertEqual(entry.labels, ["101", "102", "201"])
        XCTAssertEqual(entry.text, "202")
    }

    func testSuccessorsPreservePaddingAndAdvancePrefixesAndLetters() {
        XCTAssertEqual(BuildingUnitLabels.next(after: "009"), "010")
        XCTAssertEqual(BuildingUnitLabels.next(after: "099"), "100")
        XCTAssertEqual(BuildingUnitLabels.next(after: "PH9"), "PH10")
        XCTAssertEqual(BuildingUnitLabels.next(after: "B-2"), "B-3")
        XCTAssertEqual(BuildingUnitLabels.next(after: "Z"), "AA")
        XCTAssertEqual(BuildingUnitLabels.next(after: "AZ"), "BA")
        XCTAssertNil(BuildingUnitLabels.next(after: "BASEMENT"))
        XCTAssertEqual(BuildingUnitLabels.next(after: "9999999999999999999"), "10000000000000000000")
        XCTAssertNil(BuildingUnitLabels.next(after: "99999999999999999999"))
    }

    func testSuggestionsSkipSavedUnitsAndAlreadyEnteredUnits() throws {
        var entry = BuildingUnitEntry()
        entry.text = "C, A"
        try entry.submit(existing: ["B", "D"])
        XCTAssertEqual(entry.labels, ["C", "A"])
        XCTAssertEqual(entry.text, "E")
    }

    func testPastedListsDeduplicateAndRemovingChipExcludesItFromSave() throws {
        var entry = BuildingUnitEntry()
        entry.text = "a, B\nC; a"
        try entry.submit(existing: [])
        XCTAssertEqual(entry.labels, ["A", "B", "C"])
        entry.remove("B")
        XCTAssertEqual(entry.labels, ["A", "C"])
        XCTAssertFalse(entry.labels.contains(entry.text))
    }

    func testInvalidInputAndBatchLimitKeepAcceptedUnitsIntact() throws {
        var entry = BuildingUnitEntry()
        entry.text = "A"
        try entry.submit(existing: [])
        entry.text = "Unit B"
        XCTAssertThrowsError(try entry.submit(existing: []))
        XCTAssertEqual(entry.labels, ["A"])

        entry = BuildingUnitEntry()
        entry.text = (1...200).map(String.init).joined(separator: ",")
        try entry.submit(existing: [])
        XCTAssertEqual(entry.labels.count, 200)
        XCTAssertThrowsError(try entry.submit(existing: []))
        XCTAssertEqual(entry.labels.count, 200)
        XCTAssertEqual(entry.text, "201")
    }
}

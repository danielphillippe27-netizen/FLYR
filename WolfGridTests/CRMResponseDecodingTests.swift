import XCTest
@testable import WolfGrid

final class CRMResponseDecodingTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    func testOptionalIdentifiersPreserveStringAndIntegerRules() throws {
        let cases: [(String, String?)] = [
            (#""abc""#, "abc"), (#""  ""#, "  "), ("123", "123"),
            ("0", "0"), ("-12", "-12"), ("1.5", nil),
            ("true", nil), ("null", nil), ("[]", nil), ("{}", nil)
        ]
        for (value, expected) in cases {
            let fub = try decode(FUBPushLeadResponse.self, "{\"success\":true,\"fubEventId\":\(value)}")
            let boards = try decode(MondayBoardsResponse.self, "{\"accountId\":\(value)}")
            let status = try decode(MondayStatusResponse.self, "{\"accountId\":\(value),\"workspaceId\":\(value)}")
            XCTAssertEqual(fub.fubEventId, expected, value)
            XCTAssertEqual(boards.accountId, expected, value)
            XCTAssertEqual(status.accountId, expected, value)
            XCTAssertEqual(status.workspaceId, expected, value)
        }
        XCTAssertNil(try decode(FUBPushLeadResponse.self, #"{"success":true}"#).fubEventId)
        XCTAssertNil(try decode(MondayBoardsResponse.self, "{}").accountId)
        XCTAssertNil(try decode(MondayStatusResponse.self, "{}").workspaceId)
    }

    func testRequiredBoardIdentifierRetainsErrorAndCodingPath() throws {
        for value in ["null", "true", "1.5", "[]", "{}"] {
            XCTAssertThrowsError(try decode(MondayBoardsResponse.self,
                "{\"boards\":[{\"id\":\(value),\"name\":\"Board\"}]}")
            ) { error in
                guard case DecodingError.typeMismatch(let type, let context) = error else {
                    return XCTFail("Expected type mismatch, got \(error)")
                }
                XCTAssertTrue(type == String.self)
                XCTAssertEqual(context.codingPath.map(\.stringValue), ["boards", "Index 0", "id"])
                XCTAssertEqual(context.debugDescription, "Expected string or int value.")
            }
        }
        XCTAssertThrowsError(try decode(MondayBoardSummary.self, #"{"name":"Board"}"#))
        let board = try decode(MondayBoardSummary.self, #"{"id":42,"name":"Board"}"#)
        XCTAssertEqual(board.id, "42")
        XCTAssertEqual(board.columns, [])
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(board)) as? [String: Any]
        XCTAssertEqual(encoded?["id"] as? String, "42")
    }

    func testFlexibleBooleansMatchAcrossProviders() throws {
        let cases: [(String, Bool?)] = [
            ("true", true), ("false", false), ("1", true), ("0", false), ("-2", true),
            (#"" YES ""#, true), (#""No""#, false), (#""1""#, true), (#""0""#, false),
            (#""TRUE""#, true), (#""false""#, false), (#""unknown""#, nil),
            ("null", nil), ("1.5", nil), ("[]", nil), ("{}", nil)
        ]
        for (value, expected) in cases {
            let monday = try decode(MondayStatusResponse.self, "{\"connected\":\(value),\"isConnected\":\(value)}")
            let boldTrail = try decode(BoldTrailPushLeadResponse.self, "{\"success\":\(value)}")
            XCTAssertEqual(monday.connected, expected, value)
            XCTAssertEqual(monday.isConnected, expected, value)
            XCTAssertEqual(boldTrail.success, expected ?? false, value)
        }
        XCTAssertNil(try decode(MondayStatusResponse.self, "{}").connected)
        XCTAssertFalse(try decode(BoldTrailPushLeadResponse.self, "{}").success)
    }

    func testProviderSpecificDecodingRemainsDistinct() throws {
        let boldTrail = try decode(BoldTrailPushLeadResponse.self,
            #"{"success":true,"remoteContactId":" ","contact_id":1.5}"#)
        XCTAssertEqual(boldTrail.remoteContactId, "1.5")
        let fub = try decode(FUBPushLeadResponse.self,
            #"{"success":true,"fubEventId":" ","fubPersonId":"42","fubNoteId":"bad"}"#)
        XCTAssertEqual(fub.fubEventId, " ")
        XCTAssertEqual(fub.fubPersonId, 42)
        XCTAssertNil(fub.fubNoteId)
        XCTAssertThrowsError(try decode(FUBPushLeadResponse.self, #"{"success":"true"}"#))
    }
}

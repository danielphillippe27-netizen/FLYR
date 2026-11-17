import XCTest
import GRDB
@testable import WolfGrid

final class FarmMapPerformanceTests: XCTestCase {
    func testHouseNotesAndPendingVisitsSurviveStatusChangeAndDatabaseReopen() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("field.sqlite").path
        let campaign = UUID(), home = UUID()
        let firstTime = Date(timeIntervalSince1970: 1800000000)
        var first: AddressStatusRow!
        var latest: AddressStatusRow!
        do {
            let queue = try DatabaseQueue(path: path)
            try OfflineMigrations.migrator().migrate(queue)
            let repository = CampaignRepository(dbQueue: queue)
            first = try await saveNoteTestStatus(repository, campaign: campaign, homes: [home],
                status: .talked, notes: "Return after 6", at: firstTime).first
            latest = try await saveNoteTestStatus(repository, campaign: campaign, homes: [home],
                status: .delivered, notes: nil, at: firstTime.addingTimeInterval(1)).first
            XCTAssertEqual(latest.notes, "Return after 6")
        }
        // A new connection/repository reads only persisted data, like a fresh app launch.
        let queue = try DatabaseQueue(path: path)
        let repository = CampaignRepository(dbQueue: queue)
        let reopened = await repository.getStatuses(campaignId: campaign)
        XCTAssertEqual(reopened[home]?.notes, "Return after 6")
        XCTAssertEqual(reopened[home]?.status, .delivered)
        XCTAssertEqual(reopened[home]?.visitCount, 2)
        try await queue.read { db in
            let entries = try OutboxEntry.fetchAll(db)
            XCTAssertEqual(entries.count, 2)
            XCTAssertEqual(Set(entries.map(\.clientMutationId)).count, 2)
            let payloads = entries.compactMap { $0.decodedPayload(AddressStatusOutboxPayload.self) }
            XCTAssertEqual(payloads.first { $0.status == "talked" }?.notes, "Return after 6")
            // Send the user's delta, not an old cached note that could overwrite server changes.
            XCTAssertNil(payloads.first { $0.status == "delivered" }?.notes)
            XCTAssertEqual(payloads.compactMap { $0.baseRevisions?[home.uuidString.lowercased()] }.sorted(), [0, 1])
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT notes FROM cached_address_statuses"), "Return after 6")
        }
        _ = await repository.upsertStatuses(rows: [first], preserveDirty: false, acknowledgingThrough: firstTime)
        try await repository.markStatusRowsSynced(campaignId: campaign, addressIds: [home], acknowledgingThrough: firstTime)
        let pending = await repository.getDirtyStatuses(campaignId: campaign)
        XCTAssertEqual(pending[home]?.notes, "Return after 6")
        XCTAssertEqual(pending[home]?.status, .delivered)
        _ = await repository.upsertStatuses(rows: [latest], preserveDirty: false,
            acknowledgingThrough: firstTime.addingTimeInterval(1))
        _ = await repository.upsertStatuses(rows: [first])
        let settled = await repository.getStatuses(campaignId: campaign)
        XCTAssertEqual(settled[home]?.notes, "Return after 6")
        XCTAssertEqual(settled[home]?.visitCount, 2)
        let remaining = await repository.getDirtyStatuses(campaignId: campaign)
        XCTAssertTrue(remaining.isEmpty)
    }

    func testBulkStatusPreservesEachHomesNotesAndExplicitResetClearsThem() async throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let repository = CampaignRepository(dbQueue: queue)
        let campaign = UUID(), first = UUID(), second = UUID()
        let time = Date(timeIntervalSince1970: 1800000000)
        _ = try await saveNoteTestStatus(repository, campaign: campaign, homes: [first],
            status: .talked, notes: "First home's note", at: time)
        _ = try await saveNoteTestStatus(repository, campaign: campaign, homes: [second],
            status: .talked, notes: "Second home's note", at: time)
        for blank in [nil, "", "   "] as [String?] {
            let rows = try await saveNoteTestStatus(repository, campaign: campaign, homes: [first, second],
                status: .noAnswer, notes: blank, at: time.addingTimeInterval(1))
            XCTAssertEqual(rows.first { $0.addressId == first }?.notes, "First home's note")
            XCTAssertEqual(rows.first { $0.addressId == second }?.notes, "Second home's note")
        }
        let replacement = try await saveNoteTestStatus(repository, campaign: campaign, homes: [first],
            status: .talked, notes: "  Updated note  ", at: time.addingTimeInterval(2))
        XCTAssertEqual(replacement.first?.notes, "Updated note")
        for reset in [AddressStatus.none, .untouched] {
            _ = try await saveNoteTestStatus(repository, campaign: campaign, homes: [first, second],
                status: .talked, notes: "Note before reset", at: time.addingTimeInterval(2))
            let rows = try await saveNoteTestStatus(repository, campaign: campaign, homes: [first, second],
                status: reset, notes: "", at: time.addingTimeInterval(3))
            XCTAssertTrue(rows.allSatisfy { $0.notes == nil })
        }
    }

    func testOfflineUndoAndRedoRestoreOutcomesAndRejectSupersededEdits() async throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let repository = CampaignRepository(dbQueue: queue)
        let campaign = UUID(), home = UUID()
        let time = Date(timeIntervalSince1970: 1800000000)
        _ = try await saveNoteTestStatus(repository, campaign: campaign, homes: [home],
            status: .hotLead, notes: "Call Friday", at: time)
        let talked = try await saveNoteTestStatus(repository, campaign: campaign, homes: [home],
            status: .talked, notes: nil, at: time.addingTimeInterval(1))
        let mutationId = try XCTUnwrap(talked.first?.lastClientMutationId)

        let restored = try await saveNoteTestStatus(repository, campaign: campaign, homes: [home],
            status: .hotLead, notes: nil, at: time.addingTimeInterval(2), undoingMutationId: mutationId)
        XCTAssertEqual(restored.first?.status, .hotLead)
        XCTAssertEqual(restored.first?.notes, "Call Friday")

        let undoMutationId = try XCTUnwrap(restored.first?.lastClientMutationId)
        let redone = try await saveNoteTestStatus(repository, campaign: campaign, homes: [home],
            status: .talked, notes: nil, at: time.addingTimeInterval(3), undoingMutationId: undoMutationId)
        XCTAssertEqual(redone.first?.status, .talked)
        XCTAssertEqual(redone.first?.notes, "Call Friday")

        let newer = try await saveNoteTestStatus(repository, campaign: campaign, homes: [home],
            status: .talked, notes: "New note", at: time.addingTimeInterval(4))
        do {
            _ = try await saveNoteTestStatus(repository, campaign: campaign, homes: [home],
                status: .talked, notes: nil, at: time.addingTimeInterval(5), undoingMutationId: undoMutationId)
            XCTFail("A redo must not overwrite a newer outcome")
        } catch let error as NSError {
            XCTAssertEqual(error.domain, "OfflineStatus")
            XCTAssertEqual(error.code, 3)
        }

        let current = await repository.getStatuses(campaignId: campaign)
        XCTAssertEqual(current[home]?.lastClientMutationId, newer.first?.lastClientMutationId)
        XCTAssertEqual(current[home]?.notes, "New note")
        try await queue.read { db in
            let entries = try OutboxEntry.fetchAll(db)
            XCTAssertEqual(entries.count, 5)
            let redo = entries.first { $0.clientMutationId == redone.first?.lastClientMutationId }
            let redoPayload = redo?.decodedPayload(AddressStatusOutboxPayload.self)
            XCTAssertEqual(redoPayload?.baseRevisions?[home.uuidString.lowercased()], 3)
            XCTAssertEqual(redoPayload?.status, AddressStatus.talked.rawValue)
            XCTAssertEqual(redoPayload?.undoingMutationId, undoMutationId)
            let undo = entries.first { $0.clientMutationId == restored.first?.lastClientMutationId }
            let payload = undo?.decodedPayload(AddressStatusOutboxPayload.self)
            XCTAssertEqual(payload?.baseRevisions?[home.uuidString.lowercased()], 2)
            XCTAssertEqual(payload?.status, AddressStatus.hotLead.rawValue)
            XCTAssertEqual(payload?.undoingMutationId, mutationId)
            XCTAssertNil(CampaignMutationConflictResolver.rebasedPayloadJSON(for: try XCTUnwrap(undo), canonicalRevision: 4))
        }
    }

    private func saveNoteTestStatus(_ repository: CampaignRepository, campaign: UUID, homes: [UUID],
        status: AddressStatus, notes: String?, at time: Date, undoingMutationId: String? = nil) async throws -> [AddressStatusRow] {
        try await repository.updateStatusLocally(addressIds: homes, campaignId: campaign,
            buildingId: nil, status: status, notes: notes, occurredAt: time, sessionId: nil,
            farmExecutionContext: nil, undoingMutationId: undoingMutationId) { revisions in
            AddressStatusOutboxPayload(campaignId: campaign.uuidString, addressIds: homes.map(\.uuidString),
                buildingId: nil, status: status.rawValue, notes: notes, sessionId: nil,
                sessionTargetId: nil, sessionEventType: nil, latitude: nil, longitude: nil,
                occurredAt: OfflineDateCodec.string(from: time), farmExecutionContext: nil,
                baseRevisions: revisions, overrideReason: nil, undoingMutationId: undoingMutationId)
        }
    }

    func testRoundCacheNeverLeaksLifetimeOrOtherRoundColours() async throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let repository = CampaignRepository(dbQueue: queue)
        let campaign = UUID(), home = UUID()
        let data = try JSONSerialization.data(withJSONObject: ["address_id": home.uuidString,
            "campaign_id": campaign.uuidString, "status": "talked", "updated_at": 100])
        let row = try JSONDecoder().decode(AddressStatusRow.self, from: data)
        try await repository.cacheRoundStatuses(campaignId: campaign, cycle: 1, rows: [row])
        try await repository.cacheRoundStatuses(campaignId: campaign, cycle: 2, rows: [])
        let first = try await repository.roundStatuses(campaignId: campaign, cycle: 1, requireSnapshot: true)
        let second = try await repository.roundStatuses(campaignId: campaign, cycle: 2, requireSnapshot: true)
        XCTAssertEqual(first[home]?.status, .talked)
        XCTAssertTrue(second.isEmpty)
        do {
            _ = try await repository.roundStatuses(campaignId: campaign, cycle: 3, requireSnapshot: true)
            XCTFail("Missing progress must produce a retry state, never an empty successful load")
        } catch { }
    }

    func testCalendarAndUnnumberedPlansDoNotAdvanceRounds() throws {
        let data = try JSONSerialization.data(withJSONObject: ["id": UUID().uuidString,
            "owner_id": UUID().uuidString, "name": "Farm", "start_date": 0, "end_date": 999999999,
            "created_at": 0, "frequency": 1, "active_cycle_number": 1])
        let farm = try JSONDecoder().decode(Farm.self, from: data)
        let touches = (0..<12).map { index in FarmTouch(farmId: farm.id,
            date: Date().addingTimeInterval(Double(index) * 86400 * 30), type: .flyer, mode: "flyer", title: "Planned visit") }
        XCTAssertEqual(Set(FarmCycleResolver.resolveTouches(touches, touchesPerInterval: 2).map(\.cycleNumber)), [1])
        XCTAssertEqual(FarmCycleResolver.buildCycles(farm: farm, touches: touches).map(\.cycleNumber), [1])
    }

    func testFarmCampaignLinkSurvivesReopenAndDoesNotFollowHistoricalTouches() async throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let farm = UUID(), campaign = UUID(), historical = UUID()
        let repository = FarmOfflineRepository(dbQueue: queue)
        await repository.cacheLinkedCampaign(farmId: farm, campaignId: campaign)
        try await queue.write { db in
            let touch = FarmTouch(farmId: farm, date: Date(), type: .flyer, mode: "flyer", title: "Old", campaignId: historical)
            try FarmOfflineRepository.persistSessionTouch(touch, in: db)
        }
        let reopened = FarmOfflineRepository(dbQueue: queue)
        let stored = await reopened.getCachedLinkedCampaign(farmId: farm)
        XCTAssertEqual(stored, campaign)
        await reopened.removeCachedFarm(id: farm)
        let removed = await reopened.getCachedLinkedCampaign(farmId: farm)
        XCTAssertNil(removed)
    }

    func testLegacyFarmLinkRejectsAmbiguousHistoricalCampaigns() async throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let farm = UUID(), first = UUID()
        let repository = FarmOfflineRepository(dbQueue: queue)
        try await queue.write { db in
            try FarmOfflineRepository.persistSessionTouch(FarmTouch(farmId: farm, date: Date(), type: .flyer, mode: "flyer", title: "First", campaignId: first), in: db)
        }
        let unique = await repository.getUnambiguousLegacyCampaign(farmId: farm)
        XCTAssertEqual(unique, first)
        try await queue.write { db in
            try FarmOfflineRepository.persistSessionTouch(FarmTouch(farmId: farm, date: Date(), type: .flyer, mode: "flyer", title: "Other", campaignId: UUID()), in: db)
        }
        let ambiguous = await repository.getUnambiguousLegacyCampaign(farmId: farm)
        XCTAssertNil(ambiguous)
    }

    private struct FullFixture: Decodable { let bundle: CanonicalCampaignMapBundle }

    func testEarlierFarmAcknowledgementKeepsLaterOutcomeDirty() async throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let repository = FarmOfflineRepository(dbQueue: queue)
        let home = UUID(), time = Date(timeIntervalSince1970: 1800000000)
        let context = FarmExecutionContext(farmId: UUID(), farmName: "Test", touchId: UUID(),
            touchTitle: "Doors", touchDate: time, touchType: .doorKnock, campaignId: UUID(),
            cycleNumber: 1, cycleName: nil)
        await repository.recordAddressOutcome(context: context, addressId: home, status: .noAnswer,
            notes: nil, occurredAt: time, dirty: true)
        await repository.recordAddressOutcome(context: context, addressId: home, status: .talked,
            notes: nil, occurredAt: time.addingTimeInterval(1), dirty: true)
        try await repository.markAddressOutcomeSynced(context: context, addressId: home, acknowledgingThrough: time)
        try await queue.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT dirty FROM cached_farm_touch_address_statuses"), 1)
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT status FROM cached_farm_touch_address_statuses"), "talked")
        }
    }

    func testEarlierSyncCannotEraseNewerLocalStatusOrItsPendingFlag() async throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let repository = CampaignRepository(dbQueue: queue)
        let campaign = UUID(), home = UUID()
        let firstTime = Date(timeIntervalSince1970: 1800000000)
        func save(_ status: AddressStatus, at time: Date) async throws -> AddressStatusRow {
            let rows = try await repository.updateStatusLocally(addressIds: [home], campaignId: campaign,
                buildingId: nil, status: status, notes: nil, occurredAt: time, sessionId: nil,
                farmExecutionContext: nil) { revisions in
                AddressStatusOutboxPayload(campaignId: campaign.uuidString, addressIds: [home.uuidString],
                    buildingId: nil, status: status.rawValue, notes: nil, sessionId: nil,
                    sessionTargetId: nil, sessionEventType: nil, latitude: nil, longitude: nil,
                    occurredAt: OfflineDateCodec.string(from: time), farmExecutionContext: nil,
                    baseRevisions: revisions, overrideReason: nil)
            }
            return try XCTUnwrap(rows.first)
        }
        let attempted = try await save(.noAnswer, at: firstTime)
        let talked = try await save(.talked, at: firstTime.addingTimeInterval(1))
        _ = await repository.upsertStatuses(rows: [attempted], preserveDirty: false, acknowledgingThrough: firstTime)
        try await repository.markStatusRowsSynced(campaignId: campaign, addressIds: [home], acknowledgingThrough: firstTime)
        let pending = await repository.getDirtyStatuses(campaignId: campaign)
        XCTAssertEqual(pending[home]?.status, .talked)
        XCTAssertEqual(pending[home]?.revision, 2)
        _ = await repository.upsertStatuses(rows: [talked], preserveDirty: false, acknowledgingThrough: firstTime.addingTimeInterval(1))
        let synced = await repository.getDirtyStatuses(campaignId: campaign)
        XCTAssertTrue(synced.isEmpty)
        // A network read begun before the acknowledgement must not regress the cache either.
        _ = await repository.upsertStatuses(rows: [attempted])
        let reopened = await repository.getStatuses(campaignId: campaign)
        XCTAssertEqual(reopened[home]?.status, .talked)
    }

    func testFarmOutcomeWithoutSessionQueuesOneSaveAndPreservesNotes() async throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let repository = CampaignRepository(dbQueue: queue)
        let campaign = UUID(), home = UUID()
        let context = FarmExecutionContext(farmId: UUID(), farmName: "Farm", touchId: UUID(),
            touchTitle: "Round", touchDate: Date(), touchType: .doorKnock, campaignId: campaign,
            cycleNumber: 2, cycleName: nil)
        for (status, note) in [(AddressStatus.talked, "Saved note" as String?), (.doNotKnock, nil)] {
            let time = Date()
            _ = try await repository.updateStatusLocally(addressIds: [home], campaignId: campaign,
                buildingId: nil, status: status, notes: note, occurredAt: time, sessionId: nil,
                farmExecutionContext: context) { revisions in
                AddressStatusOutboxPayload(campaignId: campaign.uuidString, addressIds: [home.uuidString],
                    buildingId: nil, status: status.rawValue, notes: note, sessionId: nil,
                    sessionTargetId: nil, sessionEventType: nil, latitude: nil, longitude: nil,
                    occurredAt: OfflineDateCodec.string(from: time), farmExecutionContext: OfflineFarmExecutionPayload(context: context),
                    baseRevisions: revisions, overrideReason: nil)
            }
        }
        try await queue.read { db in
            let entries = try OutboxEntry.fetchAll(db)
            XCTAssertEqual(entries.count, 2, "One queued operation per edit")
            XCTAssertTrue(entries.allSatisfy { $0.operation == OutboxOperation.upsertAddressStatus.rawValue })
            let payload = entries.last?.decodedPayload(AddressStatusOutboxPayload.self)
            XCTAssertEqual(payload?.farmExecutionContext?.makeContext()?.touchId, context.touchId)
            XCTAssertEqual(payload?.farmExecutionContext?.makeContext()?.cycleNumber, 2)
            let rows = try Row.fetchAll(db, sql: "SELECT * FROM cached_farm_touch_address_statuses")
            XCTAssertEqual(rows.count, 1)
            XCTAssertEqual(rows.first?["notes"] as String?, "Saved note")
            XCTAssertEqual(rows.first?["status"] as String?, AddressStatus.doNotKnock.rawValue)
            XCTAssertEqual(rows.first?["dirty"] as Int?, 1)
        }
    }

    func testAtomicStatusSaveQueuesRevisionAndRollsBackOnFarmFailure() async throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let repository = CampaignRepository(dbQueue: queue)
        let campaignId = UUID(), addressId = UUID(), sessionId = UUID()
        let context = FarmExecutionContext(farmId: UUID(), farmName: "Test", touchId: UUID(),
            touchTitle: "Doors", touchDate: Date(), touchType: .doorKnock, campaignId: campaignId,
            cycleNumber: 1, cycleName: nil)
        func save(_ status: AddressStatus) async throws -> [AddressStatusRow] {
            try await repository.updateStatusLocally(addressIds: [addressId], campaignId: campaignId,
                buildingId: "house", status: status, notes: nil, occurredAt: Date(), sessionId: sessionId,
                farmExecutionContext: context) { revisions in
                AddressStatusOutboxPayload(campaignId: campaignId.uuidString, addressIds: [addressId.uuidString],
                    buildingId: "house", status: status.rawValue, notes: nil, sessionId: sessionId.uuidString,
                    sessionTargetId: "house", sessionEventType: nil, latitude: nil, longitude: nil,
                    occurredAt: OfflineDateCodec.string(from: Date()), farmExecutionContext: OfflineFarmExecutionPayload(context: context),
                    baseRevisions: revisions, overrideReason: nil)
            }
        }
        let first = try await save(.talked)
        XCTAssertEqual(first.first?.revision, 1)
        let second = try await save(.noAnswer)
        XCTAssertEqual(second.first?.revision, 2)
        try await queue.read { db in
            let entries = try OutboxEntry.fetchAll(db)
            XCTAssertEqual(entries.count, 2)
            let revisions = entries.compactMap { $0.decodedPayload(AddressStatusOutboxPayload.self)?.baseRevisions?[addressId.uuidString.lowercased()] }.sorted()
            XCTAssertEqual(revisions, [0, 1])
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM cached_farm_touch_address_statuses"), 1)
        }
        try await queue.write { db in
            try db.execute(sql: "CREATE TRIGGER reject_test_farm_update BEFORE UPDATE ON cached_farm_touch_address_statuses BEGIN SELECT RAISE(ABORT, 'injected failure'); END")
        }
        do {
            _ = try await save(.hotLead)
            XCTFail("A farm write failure must fail the entire save")
        } catch { }
        try await queue.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sync_outbox"), 2)
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT status FROM cached_address_statuses"), AddressStatus.noAnswer.rawValue)
            XCTAssertEqual(try String.fetchOne(db, sql: "SELECT status FROM cached_farm_touch_address_statuses"), AddressStatus.noAnswer.rawValue)
        }
    }

    func testLocalSessionTouchPersistsActivityAndSyncIntentTogether() throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        let touch = FarmTouch(farmId: UUID(), cycleNumber: 2, date: Date(),
                              type: .doorKnock, mode: "doorknock", title: "Field session", campaignId: UUID())
        try queue.write { db in try FarmOfflineRepository.persistSessionTouch(touch, in: db) }
        try queue.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT dirty FROM cached_farm_touches WHERE id = ?", arguments: [touch.id.uuidString]), 1)
            let entry = try XCTUnwrap(OutboxEntry.fetchOne(db, sql: "SELECT * FROM sync_outbox WHERE entity_id = ?", arguments: [touch.id.uuidString]))
            let queued = try XCTUnwrap(entry.decodedPayload(FarmTouchOutboxPayload.self))
            XCTAssertEqual(queued.touch.id, touch.id)
            XCTAssertEqual(queued.touch.cycleNumber, 2)
            XCTAssertEqual(entry.operation, OutboxOperation.createFarmTouch.rawValue)
        }
        enum TestFailure: Error { case interrupted }
        let interrupted = FarmTouch(farmId: UUID(), date: Date(), type: .flyer, mode: "flyer", title: "Interrupted")
        XCTAssertThrowsError(try queue.write { db in
            try FarmOfflineRepository.persistSessionTouch(interrupted, in: db)
            throw TestFailure.interrupted
        })
        try queue.read { db in
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM cached_farm_touches WHERE id = ?", arguments: [interrupted.id.uuidString]), 0)
            XCTAssertEqual(try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM sync_outbox WHERE entity_id = ?", arguments: [interrupted.id.uuidString]), 0)
        }
    }

    func testFarmTouchModesUseServerValues() {
        let door = FarmTouch(farmId: UUID(), date: Date(), type: .doorKnock, mode: "door_knock", title: "Door Knock")
        let flyer = FarmTouch(farmId: UUID(), date: Date(), type: .flyer, mode: "flyer", title: "Flyer")
        let serverDoor = FarmTouch(farmId: UUID(), date: Date(), type: .doorKnock, mode: "doorknock", title: "Door Knock")
        XCTAssertEqual(door.persistedModeRawValue, "doorknock")
        XCTAssertEqual(flyer.persistedModeRawValue, "flyer")
        XCTAssertEqual(serverDoor.effectiveModeDisplayName, "Door Knock")
    }

    func testMapRevisionTracksOnlyAffectedCampaignContent() throws {
        let queue = try DatabaseQueue()
        try OfflineMigrations.migrator().migrate(queue)
        try queue.write { db in
            func revision(_ id: String) throws -> Int {
                try Int.fetchOne(db, sql: "SELECT revision FROM campaign_map_content_revisions WHERE campaign_id = ?", arguments: [id]) ?? 0
            }
            try db.execute(sql: "INSERT INTO cached_parcels(id, campaign_id, geometry_geojson) VALUES ('p', 'farm-a', '{}')")
            let first = try revision("farm-a")
            XCTAssertGreaterThan(first, 0)
            try db.execute(sql: "INSERT INTO cached_parcels(id, campaign_id, geometry_geojson) VALUES ('q', 'farm-b', '{}')")
            XCTAssertEqual(try revision("farm-a"), first)
            try db.execute(sql: "UPDATE cached_parcels SET campaign_id = 'farm-b' WHERE id = 'p'")
            XCTAssertGreaterThan(try revision("farm-a"), first)
            let moved = try revision("farm-b")
            try db.execute(sql: "DELETE FROM cached_parcels WHERE id = 'p'")
            XCTAssertGreaterThan(try revision("farm-b"), moved)
        }
    }

    func testLargeCachedMapDecodePreservesRecordOrderAndSkipsInvalidRows() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("map.sqlite").path
        var configuration = Configuration()
        configuration.journalMode = .wal
        let queue = try DatabaseQueue(path: path, configuration: configuration)
        try OfflineMigrations.migrator().migrate(queue)
        var readConfiguration = Configuration()
        readConfiguration.readonly = true
        let reader = try DatabaseQueue(path: path, configuration: readConfiguration)
        let repository = CampaignRepository(dbQueue: queue, metadataReadQueue: reader)
        let campaign = UUID().uuidString
        let geometry = MapFeatureGeoJSONGeometry(type: "Point", coordinates: .init(point: [-78.0, 44.0]))
        let ids = (0..<3001).map { _ in UUID().uuidString }
        try await queue.write { db in
            for id in ids {
                let address = AddressFeature(id: id, geometry: geometry, properties: .init(id: id, formatted: "Test address"))
                let payload = try XCTUnwrap(OfflineJSONCodec.encodeMapCache(address))
                try db.execute(sql: "INSERT INTO cached_addresses(id, campaign_id, payload_json) VALUES (?, ?, ?)", arguments: [id, campaign, payload])
            }
            try db.execute(sql: "INSERT INTO cached_addresses(id, campaign_id, payload_json) VALUES (?, ?, ?)", arguments: ["invalid", campaign, "not-json"])
        }
        let expected = try await queue.read { db in
            try String.fetchAll(db, sql: "SELECT payload_json FROM cached_addresses WHERE campaign_id = ?", arguments: [campaign])
                .compactMap { OfflineJSONCodec.decode(AddressFeature.self, from: $0)?.id }
        }
        let bundle = await repository.getCampaignMapBundle(campaignId: campaign)
        XCTAssertEqual(bundle?.addresses.features.compactMap(\.id), expected)
        XCTAssertEqual(expected.count, ids.count)
        try await queue.write { db in
            try db.execute(sql: "DELETE FROM cached_addresses WHERE id = ?", arguments: [ids[0]])
        }
        let refreshed = await repository.getCampaignMapBundle(campaignId: campaign)
        XCTAssertEqual(refreshed?.addresses.features.count, ids.count - 1)
        XCTAssertFalse(refreshed?.addresses.features.contains { $0.id == ids[0] } ?? true)
    }

    func testCompactParcelLookupUsesExactGeometry() throws {
        let directory = URL(fileURLWithPath: "/tmp/wolfgrid-bowmanville-two-latest-tiles")
        let bundleURL = directory.appendingPathComponent("bundle-v3.json")
        let packURL = directory.appendingPathComponent("canonical-geometry.wgp")
        guard FileManager.default.fileExists(atPath: bundleURL.path),
              FileManager.default.fileExists(atPath: packURL.path) else {
            throw XCTSkip("The local Bowmanville performance fixture is not available.")
        }
        let campaign = try JSONDecoder().decode(CanonicalCompactCampaign.self, from: Data(contentsOf: bundleURL, options: .mappedIfSafe))
        let index = try CanonicalCompactFieldIndex(campaign: campaign, pack: CanonicalGeometryPack(url: packURL))
        for parcel in campaign.records.parcels.prefix(500) where parcel.coordinate.count >= 2 {
            guard let geometry = try index.geometry(featureId: parcel.featureId),
                  CanonicalParcelFieldGeometry.contains(parcel.coordinate, in: geometry),
                  let found = index.parcelContaining(longitude: parcel.coordinate[0], latitude: parcel.coordinate[1]) else { continue }
            XCTAssertEqual(found.featureId, parcel.featureId)
            return
        }
        XCTFail("The fixture should contain an unambiguous parcel at its stored coordinate.")
    }

    func testBowmanvilleCachedRecordsTenTimes() async throws {
        let url = URL(fileURLWithPath: "/tmp/wolfgrid-bowmanville-two-latest-tiles/fixture.json")
        guard FileManager.default.fileExists(atPath: url.path) else { throw XCTSkip("The local Bowmanville performance fixture is not available.") }
        let fixture = try JSONDecoder.supabaseDates.decode(FullFixture.self, from: Data(contentsOf: url, options: .mappedIfSafe))
        let campaignId = UUID().uuidString
        let repository = CampaignRepository.shared
        let persisted = await repository.replaceCampaignMapBundle(campaignId: campaignId, bundle: fixture.bundle)
        XCTAssertTrue(persisted)
        guard persisted else { return }
        var measurements: [String] = []
        for iteration in 1...10 {
            // Simulate unrelated writes so each run exercises the disk decode path.
            await repository.updateDownloadState(campaignId: campaignId, status: "ready", progress: Double(iteration) / 10)
            let start = CFAbsoluteTimeGetCurrent()
            let bundle = await repository.getCampaignMapBundle(campaignId: campaignId)
            let elapsed = CFAbsoluteTimeGetCurrent() - start
            XCTAssertEqual(bundle?.addresses.features.count, fixture.bundle.addresses.features.count)
            XCTAssertEqual(bundle?.buildings.features.count, fixture.bundle.buildings.features.count)
            XCTAssertEqual(bundle?.parcels.features.count, fixture.bundle.parcels.features.count)
            XCTAssertEqual(Set(bundle?.addresses.features.compactMap(\.id) ?? []), Set(fixture.bundle.addresses.features.compactMap(\.id)))
            XCTAssertEqual(Set(bundle?.buildings.features.compactMap(\.id) ?? []), Set(fixture.bundle.buildings.features.compactMap(\.id)))
            XCTAssertEqual(Set(bundle?.parcels.features.compactMap(\.id) ?? []), Set(fixture.bundle.parcels.features.compactMap(\.id)))
            measurements.append("iteration=\(iteration) cached_records_ms=\(Int(elapsed * 1000))")
        }
        let attachment = XCTAttachment(string: measurements.joined(separator: "\n"))
        attachment.name = "Bowmanville cached-record timings"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testBowmanvilleCompactMapAndBuildingLookupTenTimes() throws {
        let directory = URL(fileURLWithPath: "/tmp/wolfgrid-bowmanville-two-latest-tiles")
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent("bundle-v3.json").path) else {
            throw XCTSkip("The local Bowmanville performance fixture is not available.")
        }
        let data = try Data(contentsOf: directory.appendingPathComponent("bundle-v3.json"), options: .mappedIfSafe)
        let packURL = directory.appendingPathComponent("canonical-geometry.wgp")
        let building = "durham_buildings:167656"
        let address = "0003ab86-a6f9-4ae1-bca6-e6776f55b772"
        var measurements: [String] = []
        for iteration in 1...10 {
            let start = CFAbsoluteTimeGetCurrent()
            let campaign = try JSONDecoder().decode(CanonicalCompactCampaign.self, from: data)
            let index = try CanonicalCompactFieldIndex(campaign: campaign, pack: CanonicalGeometryPack(url: packURL))
            let loaded = CFAbsoluteTimeGetCurrent()
            let feature = try index.exactBuildingFeature(id: building)
            let addressFeature = index.addressFeature(id: address)
            let linked = index.addressIds(forBuilding: building)
            let tapped = CFAbsoluteTimeGetCurrent()
            XCTAssertNotNil(feature)
            XCTAssertNotNil(addressFeature)
            XCTAssertTrue(linked.contains(address))
            measurements.append("iteration=\(iteration) load_ms=\(Int((loaded-start)*1000)) lookup_ms=\(Int((tapped-loaded)*1000)) buildings=\(campaign.records.buildings.count) addresses=\(campaign.records.addresses.count) parcels=\(campaign.records.parcels.count)")
        }
        let attachment = XCTAttachment(string: measurements.joined(separator: "\n"))
        attachment.name = "Bowmanville ten-run timings"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

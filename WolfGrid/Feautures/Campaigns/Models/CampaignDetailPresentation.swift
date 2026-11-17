import SwiftUI
import CoreLocation

struct CampaignDetailPresentation {
    let progressValue: Double
    let analyticsStats: [StatPill]
    let defaultShareCardData: SessionSummaryData
    let syntheticLeads: [FieldLead]
    let hasAnalytics: Bool
    let isJustListedMearnsDemo: Bool
    let totalDoors: Int
    let doorsHit: Int
    let conversations: Int
    let leads: Int
    let appointments: Int
    let sessionsCount: Int
    let progressPercent: Int
    let conversationPerDoorRate: Double
    let leadPerConversationRate: Double
    let timeLabel: String
    let distanceKm: Double

    private let campaign: CampaignV2
    private let sessions: [SessionRecord]
    private let routePoints: [CLLocationCoordinate2D]

    init(
        campaign: CampaignV2,
        sessions: [SessionRecord],
        fieldLeads: [FieldLead],
        addressStatuses: [String: AddressStatus],
        currentHomeCount: Int? = nil
    ) {
        self.campaign = campaign
        self.sessions = sessions

        let isMearnsDemoCampaign = Self.isMearnsDemoCampaign(campaign.name)
        isJustListedMearnsDemo = Self.isJustListedMearnsCampaign(campaign.name)
        let isJustSoldLivingCourtShowcase = CampaignCompletionShowcase.isJustSoldLivingCourt(campaign.name)
        let totalAddresses = currentHomeCount ?? max(campaign.addresses.count, campaign.totalFlyers)
        let realDoors = sessions.reduce(0) { $0 + $1.doorsCount }
        let realSeconds = sessions.reduce(0.0) { $0 + $1.durationSeconds }
        let realDistanceMeters = sessions.reduce(0.0) { $0 + max(0, $1.distance_meters ?? 0) }
        let realConversations = TerritoryActivityMetrics.conversations(in: sessions)
        let realAppointments = sessions.reduce(0) { $0 + $1.appointmentsCount }

        let statusCounts = Dictionary(grouping: addressStatuses.values, by: { $0 }).mapValues(\.count)
        let visitedStatusCount = Self.count(for: Self.visitedStatuses, in: statusCounts)
        let conversationStatusCount = Self.count(for: Self.conversationStatuses, in: statusCounts)
        let leadStatusCount = Self.count(for: Self.leadStatuses, in: statusCounts)
        let appointmentStatusCount = statusCounts[.appointment] ?? 0

        let leadCount = fieldLeads.count
        let clampedSessionDoors = min(totalAddresses, max(0, realDoors))
        var derivedDoors = max(clampedSessionDoors, visitedStatusCount)
        var derivedConversations = max(realConversations, conversationStatusCount)
        if derivedDoors > 0 {
            derivedConversations = min(derivedConversations, derivedDoors)
        }
        let derivedAppointments = min(
            derivedConversations,
            max(realAppointments, appointmentStatusCount)
        )
        var derivedLeadCount = max(leadCount, leadStatusCount, derivedAppointments)

        if isMearnsDemoCampaign {
            let demoDoorsFloor = max(derivedDoors, max(0, totalAddresses - 20))
            derivedDoors = min(totalAddresses, demoDoorsFloor)
            let demoConversationFloor = max(derivedConversations, max(12, Int((Double(derivedDoors) * 0.1).rounded())))
            derivedConversations = min(derivedDoors, demoConversationFloor)
        }
        if isJustSoldLivingCourtShowcase, totalAddresses > 0 {
            derivedDoors = totalAddresses
            derivedConversations = min(derivedDoors, 57)
            derivedLeadCount = min(derivedConversations, 12)
        }
        if isJustListedMearnsDemo {
            let targetDoors = totalAddresses > 0 ? min(totalAddresses, 322) : 322
            derivedDoors = targetDoors
            derivedConversations = min(targetDoors, 74)
        }

        let fallbackCoordinates = Self.routePoints(
            from: campaign.addresses,
            using: addressStatuses
        )
        let realRoutePoints = sessions.flatMap(\.pathCoordinates)
        routePoints = realRoutePoints.count >= 2 ? realRoutePoints : fallbackCoordinates

        var fallbackDistanceMeters = max(Self.pathDistance(for: routePoints) * 1.12, Double(max(derivedDoors, 1)) * 14.0)
        if isMearnsDemoCampaign {
            fallbackDistanceMeters = max(fallbackDistanceMeters, 4_200)
        }
        let totalDistanceMeters: Double
        if isJustListedMearnsDemo {
            totalDistanceMeters = 4_800
        } else {
            totalDistanceMeters = realDistanceMeters > 0 ? realDistanceMeters : fallbackDistanceMeters
        }

        let perDoorSeconds = campaign.type == .doorKnock ? 55.0 : 35.0
        var fallbackSeconds = (Double(derivedDoors) * perDoorSeconds)
            + (Double(derivedConversations) * 110.0)
            + (Double(derivedAppointments) * 240.0)
        if isMearnsDemoCampaign {
            fallbackSeconds = max(fallbackSeconds, 4 * 3600)
        }
        let totalSeconds: Double
        if isJustListedMearnsDemo {
            totalSeconds = 6_180 // 1h 43m
        } else {
            totalSeconds = realSeconds > 0 ? realSeconds : fallbackSeconds
        }

        let derivedProgress = totalAddresses > 0 ? min(1.0, Double(derivedDoors) / Double(totalAddresses)) : 0
        let resolvedProgressValue = derivedProgress > 0 ? derivedProgress : campaign.progress
        let resolvedProgressPercent = Int((resolvedProgressValue * 100).rounded())
        progressValue = resolvedProgressValue
        progressPercent = resolvedProgressPercent

        let normalizedDistanceKm = totalDistanceMeters / 1000.0
        let convoPerDoor = derivedDoors > 0
            ? Double(derivedConversations) / Double(derivedDoors) * 100.0
            : 0
        let leadPerConversation = derivedConversations > 0
            ? Double(derivedLeadCount) / Double(derivedConversations) * 100.0
            : 0
        timeLabel = Self.formatDuration(totalSeconds)
        distanceKm = normalizedDistanceKm
        totalDoors = totalAddresses
        doorsHit = derivedDoors
        conversations = derivedConversations
        leads = derivedLeadCount
        appointments = derivedAppointments
        sessionsCount = sessions.count
        conversationPerDoorRate = convoPerDoor
        leadPerConversationRate = leadPerConversation

        analyticsStats = [
            StatPill(value: "\(totalAddresses)", label: "Total Doors"),
            StatPill(value: "\(derivedDoors)", label: "Doors Hit"),
            StatPill(value: "\(derivedConversations)", label: "Convo's"),
            StatPill(value: "\(derivedLeadCount)", label: "Leads"),
            StatPill(value: String(format: "%.1f%%", convoPerDoor), label: "Convo / Door"),
            StatPill(value: String(format: "%.1f%%", leadPerConversation), label: "Lead / Convo"),
            StatPill(value: timeLabel, label: "Time"),
            StatPill(value: String(format: "%.1f", normalizedDistanceKm), label: "Km")
        ]

        defaultShareCardData = SessionSummaryData(
            distance: totalDistanceMeters,
            time: totalSeconds,
            goalType: campaign.type == .doorKnock ? .knocks : .flyers,
            goalAmount: totalAddresses,
            pathCoordinates: routePoints,
            renderedPathSegments: nil,
            completedCount: derivedDoors,
            conversationsCount: derivedConversations,
            startTime: sessions.last?.start_time ?? campaign.createdAt
        )

        syntheticLeads = fieldLeads.isEmpty || isJustSoldLivingCourtShowcase
            ? Self.makeSyntheticLeads(
                campaign: campaign,
                addressStatuses: addressStatuses,
                desiredCount: derivedLeadCount
            )
            : []

        hasAnalytics = totalAddresses > 0 || derivedDoors > 0 || totalDistanceMeters > 0 || totalSeconds > 0 || derivedConversations > 0
    }

    func shareCardData(for session: SessionRecord) -> SessionSummaryData {
        if isJustListedMearnsDemo {
            // Keep demo share card stable even when individual session data exists.
            return defaultShareCardData
        }
        let summary = session.toSummaryData()
        if Self.isMeaningful(summary) {
            return summary
        }
        return defaultShareCardData
    }

    fileprivate static let visitedStatuses: Set<AddressStatus> = [
        .noAnswer, .delivered, .talked, .appointment, .doNotKnock, .futureSeller, .hotLead
    ]

    static func verifiedProgress(homeCount: Int?, statuses: [String: AddressStatus],
                                 statusesLoaded: Bool, activitiesLoaded: Bool,
                                 hasRecordedDoors: Bool) -> Double? {
        guard let total = homeCount, statusesLoaded, activitiesLoaded else { return nil }
        // A do-not-knock flag can be set without visiting; Farm progress also
        // excludes it from completed homes.
        let visited = statuses.values.filter { $0 != .doNotKnock && visitedStatuses.contains($0) }.count
        guard !(visited == 0 && hasRecordedDoors) else { return nil }
        guard total > 0 else { return visited == 0 ? 0 : nil }
        return min(1, Double(visited) / Double(total))
    }

    private static let conversationStatuses: Set<AddressStatus> = [
        .talked, .appointment, .futureSeller, .hotLead
    ]

    private static let leadStatuses: Set<AddressStatus> = [
        .futureSeller, .appointment, .hotLead
    ]

    private static func count(for statuses: Set<AddressStatus>, in counts: [AddressStatus: Int]) -> Int {
        statuses.reduce(0) { partialResult, status in
            partialResult + (counts[status] ?? 0)
        }
    }

    private static func isMeaningful(_ summary: SessionSummaryData) -> Bool {
        summary.distance >= 150
            || summary.time >= 5 * 60
            || summary.doorsCount >= 8
            || summary.conversations >= 2
            || summary.pathCoordinates.count >= 2
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        let safeSeconds = max(0, Int(seconds.rounded()))
        let hours = safeSeconds / 3600
        let minutes = (safeSeconds % 3600) / 60

        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }

        return "\(minutes)m"
    }

    private static func routePoints(
        from addresses: [CampaignAddress],
        using addressStatuses: [String: AddressStatus]
    ) -> [CLLocationCoordinate2D] {
        let visitedAddressIDs: Set<UUID> = Set(
            addressStatuses.compactMap { key, status in
                guard visitedStatuses.contains(status), let uuid = UUID(uuidString: key) else { return nil }
                return uuid
            }
        )

        let prioritized = addresses.filter { visitedAddressIDs.contains($0.id) && $0.coordinate != nil }
        let fallback = addresses.filter { $0.coordinate != nil }
        let source = prioritized.count >= 4 ? prioritized : fallback
        let coordinates = source.compactMap { $0.coordinate }
        guard coordinates.count >= 2 else { return coordinates }

        let sorted = coordinates.sorted {
            if abs($0.latitude - $1.latitude) < 0.00005 {
                return $0.longitude < $1.longitude
            }
            return $0.latitude < $1.latitude
        }

        let chunkSize = max(3, Int(Double(sorted.count).squareRoot().rounded()))
        var route: [CLLocationCoordinate2D] = []
        var row = 0
        for start in stride(from: 0, to: sorted.count, by: chunkSize) {
            let end = min(start + chunkSize, sorted.count)
            let slice = Array(sorted[start..<end])
            route.append(contentsOf: row.isMultiple(of: 2) ? slice : slice.reversed())
            row += 1
        }
        return route
    }

    private static func pathDistance(for coordinates: [CLLocationCoordinate2D]) -> Double {
        guard coordinates.count >= 2 else { return 0 }
        return zip(coordinates, coordinates.dropFirst()).reduce(0) { partialResult, pair in
            let start = CLLocation(latitude: pair.0.latitude, longitude: pair.0.longitude)
            let end = CLLocation(latitude: pair.1.latitude, longitude: pair.1.longitude)
            return partialResult + start.distance(from: end)
        }
    }

    private static func makeSyntheticLeads(
        campaign: CampaignV2,
        addressStatuses: [String: AddressStatus],
        desiredCount: Int
    ) -> [FieldLead] {
        guard desiredCount > 0 else { return [] }

        let preferredAddresses = campaign.addresses.filter { address in
            guard let status = addressStatuses[address.id.uuidString] else { return false }
            return leadStatuses.contains(status)
        }
        let sourceAddresses = (preferredAddresses.isEmpty ? campaign.addresses : preferredAddresses).prefix(max(3, desiredCount))
        let names = [
            "Sarah Thompson",
            "Chris Bennett",
            "Maya Singh",
            "Ethan Parker",
            "Olivia Chen",
            "Daniela Reyes",
            "Marcus Lee",
            "Priya Kapoor",
            "Jordan Miller",
            "Ava Williams",
            "Noah Campbell",
            "Grace Patel"
        ]
        let notes = [
            "Asked for a market update next week.",
            "Interested in recent solds nearby.",
            "Wants a follow-up call about timing.",
            "Mentioned they may list this summer.",
            "Requested a home value estimate."
        ]

        return Array(sourceAddresses.enumerated()).map { index, address in
            FieldLead(
                userId: campaign.id,
                address: address.address,
                name: names[index % names.count],
                status: .interested,
                notes: notes[index % notes.count],
                campaignId: campaign.id,
                createdAt: Date().addingTimeInterval(Double(-(index + 1) * 3600)),
                updatedAt: Date().addingTimeInterval(Double(-(index + 1) * 1800))
            )
        }
    }

    private static func isMearnsDemoCampaign(_ campaignName: String) -> Bool {
        let normalized = campaignName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.contains("mearns")
    }

    private static func isJustListedMearnsCampaign(_ campaignName: String) -> Bool {
        let normalized = campaignName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.contains("mearns") && normalized.contains("just listed")
    }
}

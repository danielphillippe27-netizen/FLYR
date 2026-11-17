import Foundation
import CryptoKit

/// Stores compact field metadata separately from the immutable, checksummed
/// WKB package. A failed replacement never removes the last good cache.
actor CanonicalCompactCampaignStore {
    enum CacheError: Error { case invalidScope, wrongCampaign, invalidGeometry }
    static let shared = CanonicalCompactCampaignStore()
    private let root: URL
    private struct FileStamp: Equatable {
        let size: UInt64
        let modified: Date
        let inode: UInt64
        let device: UInt64
        init(_ url: URL) throws {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
            modified = attributes[.modificationDate] as? Date ?? .distantPast
            inode = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
            device = (attributes[.systemNumber] as? NSNumber)?.uint64Value ?? 0
        }
    }
    private struct WarmIndex {
        let metadata: URL
        let metadataStamp: FileStamp
        let geometry: URL
        let geometryStamp: FileStamp
        let index: CanonicalCompactFieldIndex
    }
    // One scoped, validated index. A replacement or in-place change to either
    // file invalidates it; unchanged immutable data need not be decoded twice.
    private var warmIndex: WarmIndex?

    private func remember(_ index: CanonicalCompactFieldIndex, metadata: URL, geometry: URL) throws {
        warmIndex = try WarmIndex(metadata: metadata, metadataStamp: FileStamp(metadata),
            geometry: geometry, geometryStamp: FileStamp(geometry), index: index)
    }

    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CanonicalCompactCampaigns", isDirectory: true)
    }

    func save(data: Data, campaignId: String, userId: String, workspaceId: String?, geometryURL: URL) throws -> CanonicalCompactFieldIndex {
        let index = try validatedIndex(data: data, campaignId: campaignId, geometryURL: geometryURL)
        let destination = try file(campaignId: campaignId, userId: userId, workspaceId: workspaceId)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
        try remember(index, metadata: destination, geometry: geometryURL)
        return index
    }

    func load(campaignId: String, userId: String, workspaceId: String?, geometryURL: URL? = nil) throws -> CanonicalCompactFieldIndex? {
        let destination = try file(campaignId: campaignId, userId: userId, workspaceId: workspaceId)
        guard FileManager.default.fileExists(atPath: destination.path) else { return nil }
        if let warmIndex, warmIndex.metadata == destination,
           geometryURL == nil || geometryURL == warmIndex.geometry,
           try FileStamp(destination) == warmIndex.metadataStamp,
           try FileStamp(warmIndex.geometry) == warmIndex.geometryStamp {
            return warmIndex.index
        }
        let index = try validatedIndex(data: Data(contentsOf: destination, options: .mappedIfSafe),
            campaignId: campaignId, geometryURL: geometryURL)
        let geometry = try geometryURL ?? CanonicalTilePackageStore.exactGeometryURL(for: index.campaign.tiles)
        try remember(index, metadata: destination, geometry: geometry)
        return index
    }

    private func file(campaignId: String, userId: String, workspaceId: String?) throws -> URL {
        guard !campaignId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !userId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw CacheError.invalidScope }
        let scope = try JSONEncoder().encode([userId.lowercased(), workspaceId?.lowercased() ?? "", campaignId.lowercased()])
        let name = SHA256.hash(data: scope).map { String(format: "%02x", $0) }.joined()
        return root.appendingPathComponent("\(name).json")
    }

    private func validatedIndex(data: Data, campaignId: String, geometryURL: URL?) throws -> CanonicalCompactFieldIndex {
        let campaign = try JSONDecoder().decode(CanonicalCompactCampaign.self, from: data)
        guard campaign.campaignId.caseInsensitiveCompare(campaignId) == .orderedSame else { throw CacheError.wrongCampaign }
        guard let expected = campaign.tiles.geometryPack else { throw CacheError.invalidGeometry }
        let geometryURL = try geometryURL ?? CanonicalTilePackageStore.exactGeometryURL(for: campaign.tiles)
        let bytes = try Data(contentsOf: geometryURL, options: .mappedIfSafe)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard bytes.count == expected.byteLength, digest == expected.sha256.lowercased() else { throw CacheError.invalidGeometry }
        return try CanonicalCompactFieldIndex(campaign: campaign, pack: CanonicalGeometryPack(url: geometryURL))
    }
}

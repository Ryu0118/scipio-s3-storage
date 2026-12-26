import Foundation
import CacheStorage
import SotoCore

public actor S3FrameworkStorage: FrameworkCacheStorage {
    private let storagePrefix: String?
    private let storageClient: any ObjectStorageClient
    private let compressor = Compressor()
    private var invalidArtifactKeys: Set<String> = []

    /// Makes a storage.
    /// - Parameters:
    ///   - config: A configuration of the S3 bucket.
    ///   - storagePrefix: A prefix of the object keys.
    ///   - timeout: A timeout of each request. Its meaning depends on `config`.
    ///     - `.authorized`: The time until the response headers arrive (20 seconds if `nil`).
    ///       An upload has to finish within it, so raise it for large objects.
    ///       It doesn't limit downloading a response body.
    ///     - `.publicURL`: The time a request can stay idle (60 seconds if `nil`).
    public init(
        config: S3StorageConfig,
        storagePrefix: String? = nil,
        timeout: TimeAmount? = nil
    ) throws {
        self.storageClient = switch config {
        case .publicURL(let endpoint, let bucket):
            PublicURLObjectStorageClient(endpoint: endpoint, bucket: bucket, timeout: timeout)
        case .authorized(let authorizedConfiguration):
            APIObjectStorageClient(authorizedConfiguration, timeout: timeout)
        }
        self.storagePrefix = storagePrefix
    }

    init(storageClient: some ObjectStorageClient, storagePrefix: String? = nil) {
        self.storageClient = storageClient
        self.storagePrefix = storagePrefix
    }

    public func existsValidCache(for cacheKey: some CacheKey) async throws -> Bool {
        let objectStorageKey = try constructObjectStorageKey(from: cacheKey)
        return try await storageClient.isExistObject(at: objectStorageKey)
    }

    public func fetchArtifacts(for cacheKey: some CacheKey, to destinationDir: URL) async throws {
        let objectStorageKey = try constructObjectStorageKey(from: cacheKey)
        let archiveData = try await storageClient.fetchObject(at: objectStorageKey)
        let destinationPath = destinationDir.appendingPathComponent(cacheKey.frameworkName)
        try compressor.extract(archiveData, to: destinationPath)
    }

    public func cacheFramework(_ frameworkPath: URL, for cacheKey: some CacheKey) async throws {
        let data = try compressor.compress(frameworkPath)
        let objectStorageKey = try constructObjectStorageKey(from: cacheKey)
        try await storageClient.putObject(data, at: objectStorageKey)
    }

    private func constructObjectStorageKey(from cacheKey: some CacheKey) throws -> String {
        let frameworkName = cacheKey.targetName
        let checksum = try cacheKey.calculateChecksum()
        let archiveName = "\(checksum).aar"
        return [storagePrefix, frameworkName, archiveName]
            .compactMap { $0 }
            .joined(separator: "/")
    }
}

extension S3FrameworkStorage: MacroPluginsCacheStorage {
    private enum ArtifactError: LocalizedError {
        case emptyArchive

        var errorDescription: String? {
            "The macro artifact archive is empty."
        }
    }

    public func existsArtifact(for cacheKey: some CacheKey, kind: ArtifactKind) async throws -> Bool {
        let key = try constructObjectStorageKey(from: cacheKey)
        guard !invalidArtifactKeys.contains(key) else { return false }
        return try await storageClient.isExistObject(at: key)
    }

    public func fetchArtifact(for cacheKey: some CacheKey, kind: ArtifactKind, to destination: URL) async throws {
        let key = try constructObjectStorageKey(from: cacheKey)
        do {
            let archive = try await storageClient.fetchObject(at: key)
            guard !archive.isEmpty else { throw ArtifactError.emptyArchive }
            try compressor.extract(archive, to: destination)
        } catch {
            invalidArtifactKeys.insert(key)
            throw error
        }
    }

    public func cacheArtifact(_ artifact: URL, for cacheKey: some CacheKey, kind: ArtifactKind) async throws {
        let key = try constructObjectStorageKey(from: cacheKey)
        let data = try compressor.compress(artifact)
        try await storageClient.putObject(data, at: key)
        invalidArtifactKeys.remove(key)
    }

    public func removeArtifact(for cacheKey: some CacheKey, kind: ArtifactKind) async throws {
        // Consumers may lack delete permission; a producer can replace the invalid object.
        try invalidArtifactKeys.insert(constructObjectStorageKey(from: cacheKey))
    }
}

@available(*, deprecated, renamed: "S3FrameworkStorage")
public typealias S3Storage = S3FrameworkStorage

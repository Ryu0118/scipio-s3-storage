import Foundation
import CacheStorage
import SotoCore

public actor S3ResolvedPackagesStorage: ResolvedPackagesCacheStorage {
    private let jsonDecoder = JSONDecoder()
    private let jsonEncoder = JSONEncoder()

    private let storageClient: any ObjectStorageClient
    private let storagePrefix: String?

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
        self.storagePrefix = storagePrefix
        self.storageClient = switch config {
        case .publicURL(let endpoint, let bucket):
            PublicURLObjectStorageClient(endpoint: endpoint, bucket: bucket, timeout: timeout)
        case .authorized(let authorizedConfiguration):
            APIObjectStorageClient(authorizedConfiguration, timeout: timeout)
        }
    }

    init(storageClient: some ObjectStorageClient, storagePrefix: String? = nil) {
        self.storageClient = storageClient
        self.storagePrefix = storagePrefix
    }

    public func fetchResolvedPackages(for originHash: String) async throws -> [ResolvedPackage] {
        let objectStorageKey = constructObjectStorageKey(from: originHash)
        let archiveData = try await storageClient.fetchObject(at: objectStorageKey)
        return try jsonDecoder.decode([ResolvedPackage].self, from: archiveData)
    }

    public func cacheResolvedPackages(_ resolvedPackages: [ResolvedPackage], for originHash: String) async throws {
        let data = try jsonEncoder.encode(resolvedPackages)
        let objectStorageKey = constructObjectStorageKey(from: originHash)
        try await storageClient.putObject(data, at: objectStorageKey)
    }

    public func existsValidCache(for originHash: String) async throws -> Bool {
        let objectStorageKey = constructObjectStorageKey(from: originHash)
        return try await storageClient.isExistObject(at: objectStorageKey)
    }

    private func constructObjectStorageKey(from originHash: String) -> String {
        [storagePrefix, originHash].compactMap { $0 }.joined(separator: "/")
    }
}

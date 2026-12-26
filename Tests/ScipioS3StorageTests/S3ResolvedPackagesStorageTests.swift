import Foundation
@testable import ScipioS3Storage
import Testing

struct S3ResolvedPackagesStorageTests {
    @Test(arguments: [("prefix", "prefix/origin-hash"), (nil, "origin-hash")] as [(String?, String)])
    func `resolved packages round trip under the storage prefix`(prefix: String?, expectedKey: String) async throws {
        let client = InMemoryClient()
        let storage = S3ResolvedPackagesStorage(storageClient: client, storagePrefix: prefix)
        #expect(try await !storage.existsValidCache(for: "origin-hash"))

        try await storage.cacheResolvedPackages([], for: "origin-hash")

        #expect(await client.objects.keys.sorted() == [expectedKey])
        #expect(try await storage.existsValidCache(for: "origin-hash"))
        #expect(try await storage.fetchResolvedPackages(for: "origin-hash").isEmpty)
    }
}

private actor InMemoryClient: ObjectStorageClient {
    private(set) var objects: [String: Data] = [:]

    func putObject(_ data: Data, at key: String) async throws {
        objects[key] = data
    }

    func isExistObject(at key: String) async throws -> Bool {
        objects[key] != nil
    }

    func fetchObject(at key: String) async throws -> Data {
        try #require(objects[key])
    }
}

import Foundation

enum AppPaths {
    static var applicationSupport: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("NeuralKE", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var databaseURL: URL {
        applicationSupport.appendingPathComponent("neuralke.sqlite")
    }

    static var preferencesURL: URL {
        applicationSupport.appendingPathComponent("preferences.json")
    }

    static var embeddingsDir: URL {
        let dir = applicationSupport.appendingPathComponent("embeddings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func embeddingFile(for chunkId: UUID) -> URL {
        embeddingsDir.appendingPathComponent("\(chunkId.uuidString).f32")
    }
}

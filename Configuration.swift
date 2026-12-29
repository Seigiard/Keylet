import Foundation

struct Configuration: Codable {
    var enabled: Bool
    var openAtLogin: Bool
    var settings: Preferences

    static let file = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/keylet/settings.json")

    static func read(from url: URL = file) throws -> Configuration {
        let config = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard (100...800).contains(config.settings.tap),
              (100...500).contains(config.settings.doubleTap) else {
            throw Failure("Check the tap intervals in settings.json.")
        }
        return config
    }

    func write(to url: URL = file) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(self)
        data.append(10)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

import Foundation
import UniformTypeIdentifiers

/// A completion sound choice. Built-in sounds ship in the app bundle; custom
/// sounds are copied into Application Support and referenced by file name.
enum CompletionSound: Equatable {
    case builtIn(id: String)
    case custom(fileName: String)

    static let defaultSound: CompletionSound = .builtIn(id: CompletionSoundCatalog.defaultID)

    private static let builtInPrefix = "built-in:"
    private static let customPrefix = "custom:"

    init?(storageValue: String) {
        if storageValue.hasPrefix(Self.builtInPrefix) {
            let id = String(storageValue.dropFirst(Self.builtInPrefix.count))
            guard !id.isEmpty else { return nil }
            self = .builtIn(id: id)
        } else if storageValue.hasPrefix(Self.customPrefix) {
            let name = String(storageValue.dropFirst(Self.customPrefix.count))
            guard !name.isEmpty else { return nil }
            self = .custom(fileName: name)
        } else {
            return nil
        }
    }

    /// Stable string form persisted in UserDefaults.
    var storageValue: String {
        switch self {
        case .builtIn(let id): Self.builtInPrefix + id
        case .custom(let fileName): Self.customPrefix + fileName
        }
    }
}

struct CompletionSoundOption: Identifiable, Equatable {
    let id: String
    let resource: String
    let fileExtension: String
    let titleKey: String

    func title(in language: AppLanguage) -> String { language.text(titleKey) }
}

/// Built-in completion sounds. Adding another selectable sound only needs the
/// bundled file, an entry here, and a localized title.
enum CompletionSoundCatalog {
    static let defaultID = "pop"
    static let builtIn: [CompletionSoundOption] = [
        CompletionSoundOption(id: "pop", resource: "pop", fileExtension: "mp3", titleKey: "sound.pop")
    ]

    static func option(id: String) -> CompletionSoundOption? {
        builtIn.first { $0.id == id }
    }
}

/// Where imported custom completion sounds live. The future custom sound picker
/// copies files here; playback only reads from this folder.
enum CompletionSoundStorage {
    static var customDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NotchTodo/Sounds", isDirectory: true)
    }

    /// Copies a supported audio file into the app's Sounds folder so the original
    /// can move or be deleted. Returns the stored file name for
    /// `CompletionSound.custom(fileName:)`.
    static func importCustomSound(from source: URL, into directory: URL = customDirectory) throws -> String {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        let fileExtension = source.pathExtension.lowercased()
        guard !fileExtension.isEmpty,
              UTType(filenameExtension: fileExtension)?.conforms(to: .audio) == true else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileName = UUID().uuidString.lowercased() + "." + fileExtension
        try FileManager.default.copyItem(at: source, to: directory.appendingPathComponent(fileName))
        return fileName
    }
}

/// Turns a sound choice into a file URL. Missing or unknown selections fall back
/// to the default built-in sound while it is available.
struct CompletionSoundLocator {
    var builtInURL: (CompletionSoundOption) -> URL?
    var customDirectory: URL
    var fileExists: (String) -> Bool

    static let live = CompletionSoundLocator(
        builtInURL: { Bundle.main.url(forResource: $0.resource, withExtension: $0.fileExtension) },
        customDirectory: CompletionSoundStorage.customDirectory,
        fileExists: { FileManager.default.fileExists(atPath: $0) }
    )

    func url(for sound: CompletionSound) -> URL? {
        let resolved: URL?
        switch sound {
        case .builtIn(let id):
            resolved = CompletionSoundCatalog.option(id: id).flatMap(builtInURL)
        case .custom(let fileName):
            // A stored selection must stay a plain file name inside the custom folder.
            if !fileName.isEmpty, fileName == (fileName as NSString).lastPathComponent {
                let path = customDirectory.appendingPathComponent(fileName).path
                resolved = fileExists(path) ? URL(fileURLWithPath: path) : nil
            } else {
                resolved = nil
            }
        }
        if let resolved { return resolved }
        guard sound != .defaultSound else { return nil }
        return url(for: .defaultSound)
    }
}
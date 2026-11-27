import Foundation
import ImageIO
import UniformTypeIdentifiers

struct TodoImageAttachment: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let name: String

    static func preview(at url: URL, maxPixels: Int) -> CGImage? {
        thumbnail(from: CGImageSourceCreateWithURL(url as CFURL, sourceOptions), maxPixels: maxPixels)
    }

    static func preview(data: Data, maxPixels: Int) -> CGImage? {
        thumbnail(from: CGImageSourceCreateWithData(data as CFData, sourceOptions), maxPixels: maxPixels)
    }

    private static var sourceOptions: CFDictionary {
        [kCGImageSourceShouldCache: false] as CFDictionary
    }

    private static func thumbnail(from source: CGImageSource?, maxPixels: Int) -> CGImage? {
        guard let source else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels
        ] as CFDictionary)
    }
}

/// Owns a temporary copy until the editor saves or discards the image.
final class TodoImageImport: Sendable {
    private static let maxPixels = 2560
    let attachment: TodoImageAttachment
    let url: URL

    convenience init(from source: URL) throws {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }

        var image: CGImage?
        var coordinationError: NSError?
        if accessed {
            NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { url in
                image = TodoImageAttachment.preview(at: url, maxPixels: Self.maxPixels)
            }
        } else {
            image = TodoImageAttachment.preview(at: source, maxPixels: Self.maxPixels)
        }
        if let coordinationError { throw coordinationError }
        guard let image else { throw CocoaError(.fileReadCorruptFile) }
        try self.init(image: image, name: source.lastPathComponent)
    }

    convenience init(data: Data, name: String) throws {
        guard let image = TodoImageAttachment.preview(data: data, maxPixels: Self.maxPixels) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try self.init(image: image, name: name)
    }

    private init(image: CGImage, name: String) throws {
        let hasAlpha = [.first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly].contains(image.alphaInfo)
        let attachment = TodoImageAttachment(id: UUID(), name: name)
        let type = hasAlpha ? UTType.png : UTType.jpeg
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(attachment.id.uuidString)
            .appendingPathExtension(hasAlpha ? "png" : "jpg")
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let options = hasAlpha ? nil : [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: url)
            throw CocoaError(.fileWriteUnknown)
        }
        self.attachment = attachment
        self.url = url
    }

    deinit { try? FileManager.default.removeItem(at: url) }
}

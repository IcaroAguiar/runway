import AppKit
import SwiftUI

struct UsageProviderIcon: View {
    let source: IconSource

    var body: some View {
        Group {
            if let image = Self.originals[source.providerID] {
                Image(nsImage: image).resizable().scaledToFit()
            } else {
                ProviderIcon(source: source, inset: 0.08)
            }
        }
        .accessibilityHidden(true)
    }

    static let originals: [String: NSImage] = {
        let artwork = ["claude": "svg", "codex": "png", "antigravity": "svg", "cursor": "png"]
        return artwork.reduce(into: [:]) { images, entry in
            guard let url = Bundle.runwayResources.url(
                forResource: "\(entry.key)-color", withExtension: entry.value, subdirectory: "ProviderIcons"
            ), let image = NSImage(contentsOf: url), image.isValid else {
                AppLog.warn(.menubar, "Couldn't load color mark for \(entry.key)")
                return
            }
            images[entry.key] = image
        }
    }()
}

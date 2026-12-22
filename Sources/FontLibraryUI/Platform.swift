#if canImport(SwiftUI)
import SwiftUI

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

extension Color {
    /// The background of text, such as a specimen.
    static var textBackground: Color {
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        Color(nsColor: .textBackgroundColor)
        #elseif canImport(UIKit)
        Color(uiColor: .systemBackground)
        #else
        Color.white
        #endif
    }

    /// The background of a control or a tile.
    static var tileBackground: Color {
        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        Color(nsColor: .controlBackgroundColor)
        #elseif canImport(UIKit)
        Color(uiColor: .secondarySystemBackground)
        #else
        Color.gray.opacity(0.1)
        #endif
    }
}

/// Puts text on the pasteboard.
@MainActor
func copyToPasteboard(_ text: String) {
    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #elseif canImport(UIKit) && !os(watchOS) && !os(tvOS)
    UIPasteboard.general.string = text
    #endif
}
#endif

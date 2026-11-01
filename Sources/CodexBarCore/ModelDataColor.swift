import Foundation

/// Data colour for model rows and share bars, keyed by the provider that served the model.
///
/// Three hues only (Claude clay, Codex teal, Gemini violet), muted to one lightness and chroma band
/// and stepped separately for light and dark surfaces. Every other provider, Cursor included (its mark
/// is monochrome), draws in neutral ink. A fourth hue cannot clear the colour-vision floors against all
/// three in dark mode, so beyond three the provider's logo carries identity instead of a new hue.
public enum ModelDataColor {
    public static func provider(_ provider: UsageProvider, dark: Bool) -> ProviderColor {
        // Provider-specific by design: a validated three-hue data palette; every other provider shares ink.
        switch provider {
        case .claude: ProviderColor(hex: dark ? 0xBF7858 : 0xA75E41)
        case .codex: ProviderColor(hex: dark ? 0x05A5B3 : 0x008C9A)
        case .gemini: ProviderColor(hex: dark ? 0x8A5FC9 : 0x7750B1)
        default: self.ink(dark: dark)
        }
    }

    public static func ink(dark: Bool) -> ProviderColor {
        ProviderColor(hex: dark ? 0xBEBEBE : 0x2E2E2E)
    }

    /// Whether the provider has its own hue rather than the shared ink.
    public static func hasHue(_ provider: UsageProvider) -> Bool {
        // Provider-specific by design: mirrors the three hues above.
        switch provider {
        case .claude, .codex, .gemini: true
        default: false
        }
    }
}

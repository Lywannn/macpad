public enum DisplayClassifier {
    /// Vendor ID of our own virtual display.
    public static let ownVendor: UInt32 = 0x1A1D

    /// Apple vendor ("aapl") and iPad product ("iPad") reported by Sidecar.
    private static let appleVendor: UInt32 = 0x6161706C
    private static let iPadProduct: UInt32 = 0x69506164

    /// Entries that are no display at all, which the backend leaves out of its list. An ID whose display is gone reads
    /// vendor and model 0xFFFFFFFF, CoreGraphics' answer for an invalid ID: the ended session's Sidecar display stays
    /// listed so, online and without info, for a while (acceptance 2026-12-01), and would pass for a monitor that will
    /// not come on. WindowServer's stand-in while no real display is on reads 'unkn' (SP6). A real monitor's vendor is a
    /// 16-bit EDID code, so neither is ever one.
    public static func isPhantom(vendor: UInt32) -> Bool {
        vendor == 0xFFFF_FFFF || vendor == 0x756E_6B6E
    }

    /// `product` is the display model number (`DisplayInfo.model`).
    public static func classify(vendor: UInt32, product: UInt32, isVirtual: Bool, isAirPlay: Bool) -> DisplayKind {
        if isAirPlay || (vendor == appleVendor && product == iPadProduct) { return .sidecar }
        if isVirtual { return vendor == ownVendor ? .ownVirtual : .otherVirtual }
        return .physical
    }
}

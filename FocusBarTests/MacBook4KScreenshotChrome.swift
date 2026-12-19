import AppKit
import SwiftUI

final class HiDPIOffscreenPanel: NSPanel {
    private let renderScale: CGFloat

    init(size: CGSize, scale: CGFloat) {
        self.renderScale = scale
        let origin = NSScreen.main?.frame.origin ?? .zero
        super.init(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.alphaValue = 0
        self.ignoresMouseEvents = true
        self.isReleasedWhenClosed = false
    }

    override var backingScaleFactor: CGFloat { renderScale }
}

private func applyLayerScale(_ layer: CALayer?, scale: CGFloat) {
    guard let layer else { return }
    layer.contentsScale = scale
    for sublayer in layer.sublayers ?? [] {
        applyLayerScale(sublayer, scale: scale)
    }
}

private func applyViewScale(_ view: NSView, scale: CGFloat) {
    view.wantsLayer = true
    applyLayerScale(view.layer, scale: scale)
    for subview in view.subviews {
        applyViewScale(subview, scale: scale)
    }
}

@MainActor
func renderHiDPIOffscreen<V: View>(
    _ view: V,
    size: CGSize,
    scale: CGFloat = 3.0,
    appearance: NSAppearance.Name = .aqua,
    opaqueBackground: NSColor? = .windowBackgroundColor
) throws -> Data {
    let resolvedAppearance = NSAppearance(named: appearance)
    let colorScheme: ColorScheme = appearance == .darkAqua ? .dark : .light
    let styledView = view
        .environment(\.colorScheme, colorScheme)
        .environment(\.displayScale, scale)

    let hostingView = NSHostingView(rootView: styledView)
    hostingView.appearance = resolvedAppearance
    hostingView.frame = NSRect(origin: .zero, size: size)

    let panel = HiDPIOffscreenPanel(size: size, scale: scale)
    panel.appearance = resolvedAppearance
    panel.backgroundColor = opaqueBackground ?? .clear
    panel.isOpaque = (opaqueBackground != nil)
    panel.contentView = hostingView
    defer { panel.close() }

    hostingView.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
    applyViewScale(hostingView, scale: scale)
    hostingView.layoutSubtreeIfNeeded()
    hostingView.displayIfNeeded()

    let pixelWidth = Int((size.width * scale).rounded())
    let pixelHeight = Int((size.height * scale).rounded())
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelWidth,
        pixelsHigh: pixelHeight,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "MacBook4KScreenshotChrome", code: 1)
    }
    rep.size = size

    if let opaqueBackground, let ctx = NSGraphicsContext(bitmapImageRep: rep) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        resolvedAppearance?.performAsCurrentDrawingAppearance {
            opaqueBackground.setFill()
            NSRect(origin: .zero, size: size).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    hostingView.cacheDisplay(in: hostingView.bounds, to: rep)

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "MacBook4KScreenshotChrome", code: 2)
    }
    return pngData
}

struct MacBook4KDesktopScene<Content: View>: View {
    let statusSymbol: String
    let statusTitle: String
    let highlightStatusItem: Bool
    let isDark: Bool
    let showMenuBar: Bool
    let desktopSize: CGSize
    @ViewBuilder let content: () -> Content

    init(
        statusSymbol: String = "timer",
        statusTitle: String = "",
        highlightStatusItem: Bool = false,
        isDark: Bool = false,
        showMenuBar: Bool = true,
        desktopSize: CGSize = CGSize(width: 1280, height: 800),
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.statusSymbol = statusSymbol
        self.statusTitle = statusTitle
        self.highlightStatusItem = highlightStatusItem
        self.isDark = isDark
        self.showMenuBar = showMenuBar
        self.desktopSize = desktopSize
        self.content = content
    }

    private var desktopBackground: Color {
        isDark
            ? Color(red: 0.085, green: 0.095, blue: 0.115)
            : Color(red: 0.905, green: 0.915, blue: 0.935)
    }

    private var menuBarBackground: Color {
        isDark
            ? Color(red: 0.13, green: 0.14, blue: 0.16).opacity(0.95)
            : Color.white.opacity(0.88)
    }

    var body: some View {
        ZStack(alignment: .top) {
            desktopBackground

            VStack(spacing: 0) {
                if showMenuBar {
                    menuBarStrip
                }

                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: desktopSize.width, height: desktopSize.height)
    }

    private var menuBarStrip: some View {
        HStack(spacing: 14) {
            HStack(spacing: 14) {
                Image(systemName: "applelogo")
                    .font(.system(size: 13, weight: .semibold))
                Text("FocusBar")
                    .font(.system(size: 13, weight: .bold))
                ForEach(["File", "Edit", "View", "Window", "Help"], id: \.self) { label in
                    Text(label)
                        .font(.system(size: 13, weight: .regular))
                }
            }
            .foregroundStyle(isDark ? Color.white.opacity(0.92) : Color.black.opacity(0.88))

            Spacer()

            HStack(spacing: 12) {
                HStack(spacing: 5) {
                    Image(systemName: statusSymbol)
                        .font(.system(size: 12, weight: .medium))
                    if !statusTitle.isEmpty {
                        Text(statusTitle)
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(isDark ? Color.white : Color.black)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    highlightStatusItem
                        ? (isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.10))
                        : Color.clear,
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )

                Image(systemName: "wifi")
                    .font(.system(size: 12, weight: .medium))
                Image(systemName: "battery.100")
                    .font(.system(size: 13, weight: .regular))
                Image(systemName: "switch.2")
                    .font(.system(size: 12, weight: .medium))
                Text("Sat Dec 19  9:41 AM")
                    .font(.system(size: 12.5, weight: .medium))
                    .monospacedDigit()
            }
            .foregroundStyle(isDark ? Color.white.opacity(0.92) : Color.black.opacity(0.88))
        }
        .padding(.horizontal, 16)
        .frame(height: 28)
        .background(menuBarBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))
                .frame(height: 0.5)
        }
    }
}

struct MacOSWindowChrome<Content: View>: View {
    let title: String
    let isDark: Bool
    @ViewBuilder let content: () -> Content

    private var surfaceColor: Color {
        isDark
            ? Color(red: 0.12, green: 0.12, blue: 0.13)
            : Color(red: 0.975, green: 0.975, blue: 0.98)
    }

    private var titlebarColor: Color {
        isDark
            ? Color(red: 0.16, green: 0.16, blue: 0.175)
            : Color(red: 0.95, green: 0.95, blue: 0.96)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 8) {
                    Circle().fill(Color(red: 1.0, green: 0.37, blue: 0.34)).frame(width: 12, height: 12)
                    Circle().fill(Color(red: 0.99, green: 0.74, blue: 0.18)).frame(width: 12, height: 12)
                    Circle().fill(Color(red: 0.16, green: 0.78, blue: 0.25)).frame(width: 12, height: 12)
                    Spacer()
                }
                .padding(.leading, 14)

                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(isDark ? Color.white.opacity(0.85) : Color.black.opacity(0.82))
            }
            .frame(height: 36)
            .background(titlebarColor)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))
                    .frame(height: 0.5)
            }

            content()
                .background(surfaceColor)
        }
        .background(surfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: .black.opacity(isDark ? 0.45 : 0.16), radius: 22, x: 0, y: 12)
    }
}

struct MacOSPopoverChrome<Content: View>: View {
    let isDark: Bool
    @ViewBuilder let content: () -> Content

    private var surfaceColor: Color {
        isDark
            ? Color(red: 0.14, green: 0.14, blue: 0.155)
            : Color(red: 0.975, green: 0.975, blue: 0.985)
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            PopoverTriangle()
                .fill(surfaceColor)
                .frame(width: 22, height: 10)
                .padding(.trailing, 206)

            content()
                .background(surfaceColor)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.12), lineWidth: 1)
                )
        }
        .shadow(color: .black.opacity(isDark ? 0.48 : 0.18), radius: 20, x: 0, y: 10)
    }
}

private struct PopoverTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

import SwiftUI
import AppKit

extension StickyColor {
    var color: Color {
        switch self {
        case .yellow: Color(red: 1.00, green: 0.85, blue: 0.30)
        case .orange: Color(red: 1.00, green: 0.60, blue: 0.28)
        case .pink:   Color(red: 1.00, green: 0.52, blue: 0.68)
        case .purple: Color(red: 0.70, green: 0.55, blue: 1.00)
        case .blue:   Color(red: 0.40, green: 0.68, blue: 1.00)
        case .green:  Color(red: 0.50, green: 0.84, blue: 0.46)
        case .gray:   Color(red: 0.66, green: 0.66, blue: 0.70)
        }
    }
}

/// Frosted glass that blurs the desktop behind the window, with the project color
/// washed over it. `strength` runs from clear glass (0) to a solid sticky note (1).
/// Uses the system's own blur, so it costs almost nothing.
struct GlassBackdrop: View {
    var tint: Color
    var strength: Double
    /// System Settings → Accessibility → Display → Reduce transparency: go solid.
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if reduceTransparency {
                Color(nsColor: .windowBackgroundColor)
            } else {
                VisualEffect()
            }
            tint.opacity(reduceTransparency ? 0.9 : 0.12 + strength * 0.88)
            LinearGradient(colors: [.white.opacity(0.18), .clear], startPoint: .top, endPoint: .center)
        }
        .ignoresSafeArea()
    }
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .popover
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Gives a SwiftUI view a handle on its NSWindow, for things SwiftUI can't do per
/// window: float on top, remember size per project, collapse to the title strip.
final class WindowHandle {
    weak var window: NSWindow?
    private var expandedHeight: CGFloat?

    var isCollapsed: Bool { expandedHeight != nil }

    /// Pinned stickies stay on top, follow you to every desktop (Space), and can sit
    /// beside full-screen apps.
    func setFloating(_ on: Bool) {
        guard let w = window else { return }
        w.level = on ? .floating : .normal
        // A window can't be both a full-screen window and a full-screen companion, so swap them.
        if on {
            w.collectionBehavior.remove(.fullScreenPrimary)
            w.collectionBehavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary])
        } else {
            w.collectionBehavior.remove([.canJoinAllSpaces, .fullScreenAuxiliary])
            w.collectionBehavior.insert(.fullScreenPrimary)
        }
        w.hidesOnDeactivate = false
    }

    /// Shrinks the window to `stripHeight`, keeping the top edge in place.
    func toggleCollapse(stripHeight: CGFloat) {
        guard let w = window else { return }
        var f = w.frame
        if let h = expandedHeight {
            f.origin.y -= h - f.height
            f.size.height = h
            expandedHeight = nil
        } else {
            expandedHeight = f.height
            f.origin.y += f.height - stripHeight
            f.size.height = stripHeight
        }
        w.setFrame(f, display: true, animate: true)
    }
}

struct WindowAccessor: NSViewRepresentable {
    let handle: WindowHandle
    var autosaveName: String?
    var floating = false

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { attach(v) }
        return v
    }

    func updateNSView(_ v: NSView, context: Context) {
        if handle.window == nil { DispatchQueue.main.async { attach(v) } } else { handle.setFloating(floating) }
    }

    private func attach(_ v: NSView) {
        guard let w = v.window, handle.window !== w else { return }
        handle.window = w
        w.isMovableByWindowBackground = false
        if let autosaveName {
            w.setFrameUsingName(autosaveName)
            w.setFrameAutosaveName(autosaveName)
        }
        handle.setFloating(floating)
    }
}

/// A small row of color dots.
struct ColorDots: View {
    var selected: StickyColor?
    var allowNone = false
    var pick: (StickyColor?) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if allowNone {
                dot(nil).overlay(Image(systemName: "slash.circle").font(.system(size: 16)).foregroundStyle(.secondary))
            }
            ForEach(StickyColor.allCases) { dot($0) }
        }
    }

    private func dot(_ c: StickyColor?) -> some View {
        Circle()
            .fill(c?.color ?? .clear)
            .frame(width: 18, height: 18)
            .overlay(Circle().strokeBorder(.primary.opacity(selected == c ? 0.8 : 0.15), lineWidth: selected == c ? 2 : 1))
            .contentShape(Circle())
            .onTapGesture { pick(c) }
            .help(c?.name ?? "No color")
    }
}

/**
 @SkillID QuickNavNavigationIconView
 @Description 统一渲染菜单项图标，避免径向菜单和设置页对 SF Symbols、App 图标、自定义图片的显示规则分叉。
 @Capabilities 渲染系统符号、读取 .app 图标、读取用户上传图片，并在资源缺失时回退到系统符号。
 @LastUpdatedBy Codex
 */
import AppKit
import QuickNavCore
import SwiftUI

/// 菜单图标的 SwiftUI 包装视图。它类似前端里的 Icon 组件：调用方只传配置，不关心图片来自系统、App 还是本地文件。
struct NavigationIconView: View {
    let icon: NavigationIcon
    let fallbackSystemImage: String
    let size: CGFloat
    let foreground: Color

    var body: some View {
        switch icon {
        case let .systemImage(name):
            Image(systemName: name)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(foreground)
        case .appIcon:
            if let nsImage = icon.fullTileImage {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: fallbackSystemImage)
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(foreground)
            }
        case let .customImage(path):
            if let nsImage = NSImage(contentsOfFile: NSString(string: path).expandingTildeInPath) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: fallbackSystemImage)
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(foreground)
            }
        }
    }
}

@MainActor
extension NavigationIcon {
    /// 图片型图标需要在径向菜单里占满整个圆角方块；SF Symbols 则仍作为居中的小符号显示。
    var fullTileImage: NSImage? {
        switch self {
        case .systemImage:
            nil
        case let .appIcon(bundleIdentifier, path):
            appIcon(bundleIdentifier: bundleIdentifier, path: path)
        case let .customImage(path):
            customImage(path: path)
        }
    }

    /// App 图标优先按 bundle identifier 查询；失败时再用保存的 .app 路径读取 Finder 同款图标。
    private func appIcon(bundleIdentifier: String?, path: String?) -> NSImage? {
        let cacheKey = "app:\(bundleIdentifier ?? ""):\(path ?? "")"
        if let cachedImage = NavigationIconImageCache.shared.image(for: cacheKey) {
            return cachedImage
        }

        let appURL = bundleIdentifier
            .flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            ?? path.map { URL(fileURLWithPath: NSString(string: $0).expandingTildeInPath) }

        guard let appURL else { return nil }
        let image = appTileImage(from: NSWorkspace.shared.icon(forFile: appURL.path))
        NavigationIconImageCache.shared.setImage(image, for: cacheKey)
        return image
    }

    /// macOS App 图标文件本身常带透明安全边距。径向菜单需要整块图标感，这里放大绘制到方形 tile 中。
    private func appTileImage(from sourceImage: NSImage) -> NSImage {
        let outputSize = NSSize(width: 256, height: 256)
        let outputImage = NSImage(size: outputSize)

        outputImage.lockFocus()
        NSColor.clear.setFill()
        NSRect(origin: .zero, size: outputSize).fill()

        let scale = max(outputSize.width / max(sourceImage.size.width, 1), outputSize.height / max(sourceImage.size.height, 1)) * 1.22
        let drawSize = NSSize(width: sourceImage.size.width * scale, height: sourceImage.size.height * scale)
        let drawRect = NSRect(
            x: (outputSize.width - drawSize.width) / 2,
            y: (outputSize.height - drawSize.height) / 2,
            width: drawSize.width,
            height: drawSize.height
        )
        sourceImage.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1)
        outputImage.unlockFocus()

        return outputImage
    }

    private func customImage(path: String) -> NSImage? {
        let expandedPath = NSString(string: path).expandingTildeInPath
        let cacheKey = "custom:\(expandedPath)"
        if let cachedImage = NavigationIconImageCache.shared.image(for: cacheKey) {
            return cachedImage
        }

        guard let image = NSImage(contentsOfFile: expandedPath) else {
            return nil
        }
        NavigationIconImageCache.shared.setImage(image, for: cacheKey)
        return image
    }
}

@MainActor
private final class NavigationIconImageCache {
    static let shared = NavigationIconImageCache()
    private let cache = NSCache<NSString, NSImage>()

    func image(for key: String) -> NSImage? {
        cache.object(forKey: key as NSString)
    }

    func setImage(_ image: NSImage, for key: String) {
        cache.setObject(image, forKey: key as NSString)
    }
}

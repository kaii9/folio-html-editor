import AppKit
import WebKit
import FolioCore

public enum WebSnapshotExportError: LocalizedError {
    case invalidDimensions
    case snapshotFailed(String)
    case pngEncodingFailed

    public var errorDescription: String? {
        switch self {
        case .invalidDimensions:
            return "Invalid dimensions for snapshot export."
        case .snapshotFailed(let message):
            return "Web snapshot failed: \(message)"
        case .pngEncodingFailed:
            return "Failed to encode snapshot image as PNG."
        }
    }
}

public enum WebSnapshotExporter {

    /// 导出整页高清长图 PNG（自动隐藏 #__folio_ui_root__，分片滚动截屏并无缝拼接，完工后恢复原滚动位置与 UI 浮层）
    public static func exportFullPagePNG(
        webView: WKWebView,
        to destinationURL: URL,
        scale: CGFloat = 2.0,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async {
                exportFullPagePNG(webView: webView, to: destinationURL, scale: scale, completion: completion)
            }
            return
        }

        let clampedScale = ImageExportMath.clampedScale(Double(scale))

        let measureAndPrepareScript = """
        (() => {
            const scrollY = window.scrollY || window.pageYOffset || 0;
            const docEl = document.documentElement;
            const body = document.body;
            const scrollHeight = Math.max(
                docEl.scrollHeight || 0,
                body ? body.scrollHeight || 0 : 0,
                docEl.offsetHeight || 0,
                body ? body.offsetHeight || 0 : 0,
                docEl.clientHeight || 0
            );
            const viewportWidth = window.innerWidth || docEl.clientWidth || (body ? body.clientWidth : 0) || 0;
            const viewportHeight = window.innerHeight || docEl.clientHeight || 0;

            const uiRoot = document.getElementById('__folio_ui_root__');
            let previousUIRootVisibility = '';
            if (uiRoot) {
                previousUIRootVisibility = uiRoot.style.visibility || '';
                uiRoot.style.visibility = 'hidden';
            }

            return {
                scrollY: scrollY,
                scrollHeight: scrollHeight,
                viewportWidth: viewportWidth,
                viewportHeight: viewportHeight,
                previousUIRootVisibility: previousUIRootVisibility
            };
        })()
        """

        webView.evaluateJavaScript(measureAndPrepareScript, in: nil, in: WebEditorViewController.editorContentWorld) { [weak webView] evalResult in
            guard case .success(let result) = evalResult else {
                if case .failure(let error) = evalResult {
                    callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed(error.localizedDescription)))
                }
                return
            }

            guard let dict = result as? [String: Any] else {
                callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed("Failed to parse page dimensions.")))
                return
            }

                let originalScrollY = (dict["scrollY"] as? NSNumber)?.doubleValue ?? (dict["scrollY"] as? Double) ?? 0.0
                let scrollHeight = (dict["scrollHeight"] as? NSNumber)?.doubleValue ?? (dict["scrollHeight"] as? Double) ?? 0.0
                let viewportWidth = (dict["viewportWidth"] as? NSNumber)?.doubleValue ?? (dict["viewportWidth"] as? Double) ?? 0.0
                let viewportHeight = (dict["viewportHeight"] as? NSNumber)?.doubleValue ?? (dict["viewportHeight"] as? Double) ?? 0.0
                let previousVisibility = dict["previousUIRootVisibility"] as? String ?? ""

                var didRestore = false
                func restoreState() {
                    guard !didRestore else { return }
                    didRestore = true

                    let visibilityStatement = previousVisibility.isEmpty
                        ? "uiRoot.style.removeProperty('visibility');"
                        : "uiRoot.style.visibility = '\(previousVisibility)';"

                    let restoreScript = """
                    (() => {
                        const uiRoot = document.getElementById('__folio_ui_root__');
                        if (uiRoot) {
                            \(visibilityStatement)
                        }
                        window.scrollTo({ top: \(originalScrollY), left: 0, behavior: 'instant' });
                    })()
                    """
                    webView?.evaluateJavaScript(restoreScript, in: nil, in: WebEditorViewController.editorContentWorld, completionHandler: nil)
                }

            guard viewportWidth > 0, scrollHeight > 0, viewportHeight > 0 else {
                restoreState()
                callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.invalidDimensions))
                return
            }

            let tiles = ImageExportMath.computeVerticalTiles(
                contentWidth: viewportWidth,
                contentHeight: scrollHeight,
                viewportHeight: viewportHeight
            )

            guard !tiles.isEmpty else {
                restoreState()
                callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.invalidDimensions))
                return
            }

            let totalHeight = tiles.last.map { $0.y + $0.height } ?? scrollHeight
            let pixelWidth = Int(round(viewportWidth * clampedScale))
            let pixelHeight = Int(round(totalHeight * clampedScale))

            guard pixelWidth > 0, pixelHeight > 0 else {
                restoreState()
                callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.invalidDimensions))
                return
            }

            guard let bitmapRep = NSBitmapImageRep(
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
                restoreState()
                callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed("Failed to allocate bitmap representation.")))
                return
            }

            guard let graphicsContext = NSGraphicsContext(bitmapImageRep: bitmapRep) else {
                restoreState()
                callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed("Failed to create graphics context for bitmap.")))
                return
            }

            graphicsContext.cgContext.clear(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))

            func captureTile(at index: Int) {
                if index >= tiles.count {
                    restoreState()
                    guard let pngData = bitmapRep.representation(using: .png, properties: [:]) else {
                        callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.pngEncodingFailed))
                        return
                    }

                    do {
                        try pngData.write(to: destinationURL, options: .atomic)
                        callCompletionOnMain(completion, result: .success(()))
                    } catch {
                        callCompletionOnMain(completion, result: .failure(error))
                    }
                    return
                }

                guard let currentWebView = webView else {
                    restoreState()
                    callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed("WebView was deallocated during export.")))
                    return
                }

                let tile = tiles[index]
                let scrollScript = "window.scrollTo({ top: \(tile.y), left: 0, behavior: 'instant' });"

                currentWebView.evaluateJavaScript(scrollScript, in: nil, in: WebEditorViewController.editorContentWorld) { [weak currentWebView] evalResult in
                    if case .failure(let scrollError) = evalResult {
                        restoreState()
                        callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed(scrollError.localizedDescription)))
                        return
                    }

                    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(80)) { [weak currentWebView] in
                        guard let activeWebView = currentWebView else {
                            restoreState()
                            callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed("WebView was deallocated during export.")))
                            return
                        }

                        activeWebView.evaluateJavaScript("window.scrollY || window.pageYOffset || 0", in: nil, in: WebEditorViewController.editorContentWorld) { [weak activeWebView] evalResult in
                            guard let finalWebView = activeWebView else {
                                restoreState()
                                callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed("WebView was deallocated during export.")))
                                return
                            }

                            let scrollYResult = try? evalResult.get()
                            let actualScrollY = (scrollYResult as? NSNumber)?.doubleValue ?? (scrollYResult as? Double) ?? tile.y
                            let localY = max(0.0, tile.y - actualScrollY)
                            let zoom = max(0.1, Double(finalWebView.pageZoom))

                            let config = WKSnapshotConfiguration()
                            config.rect = CGRect(x: 0.0, y: localY * zoom, width: tile.width * zoom, height: tile.height * zoom)
                            config.snapshotWidth = NSNumber(value: Double(tile.width * clampedScale))

                            finalWebView.takeSnapshot(with: config) { tileImage, snapshotError in
                                if let snapshotError = snapshotError {
                                    restoreState()
                                    callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed(snapshotError.localizedDescription)))
                                    return
                                }

                                guard let tileImage = tileImage else {
                                    restoreState()
                                    callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed("Snapshot returned empty image.")))
                                    return
                                }

                                let tilePixelWidth = Int(round(tile.width * clampedScale))
                                let tilePixelHeight = Int(round(tile.height * clampedScale))
                                let cgY = pixelHeight - Int(round((tile.y + tile.height) * clampedScale))

                                NSGraphicsContext.saveGraphicsState()
                                NSGraphicsContext.current = graphicsContext
                                let cgContext = graphicsContext.cgContext
                                let destRect = CGRect(x: 0, y: CGFloat(cgY), width: CGFloat(tilePixelWidth), height: CGFloat(tilePixelHeight))

                                if let cgImage = tileImage.cgImage(forProposedRect: nil, context: graphicsContext, hints: nil) {
                                    cgContext.draw(cgImage, in: destRect)
                                } else {
                                    tileImage.draw(in: destRect, from: NSRect(origin: .zero, size: tileImage.size), operation: .copy, fraction: 1.0)
                                }

                                graphicsContext.flushGraphics()
                                NSGraphicsContext.restoreGraphicsState()

                                captureTile(at: index + 1)
                            }
                        }
                    }
                }
            }

            captureTile(at: 0)
        }
    }

    /// 导出指定视口矩形内元素的透明背景高清 PNG（临时关闭 WebView 背景绘制与页面背景色，截完自动恢复）
    public static func exportTransparentElementPNG(
        webView: WKWebView,
        elementRect: CGRect,
        to destinationURL: URL,
        scale: CGFloat = 2.0,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async {
                exportTransparentElementPNG(
                    webView: webView,
                    elementRect: elementRect,
                    to: destinationURL,
                    scale: scale,
                    completion: completion
                )
            }
            return
        }

        guard elementRect.width > 0,
              elementRect.height > 0,
              !elementRect.isNull,
              !elementRect.isInfinite else {
            callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.invalidDimensions))
            return
        }

        let clampedScale = ImageExportMath.clampedScale(Double(scale))
        let originalDrawsBackground = (webView.value(forKey: "drawsBackground") as? Bool) ?? true
        webView.setValue(false, forKey: "drawsBackground")

        let injectStyleScript = """
        (() => {
            const styleId = '__folio_transparent_export__';
            if (!document.getElementById(styleId)) {
                const style = document.createElement('style');
                style.id = styleId;
                style.textContent = 'html, body { background: transparent !important; background-color: transparent !important; }';
                (document.head || document.documentElement).appendChild(style);
            }
            const uiRoot = document.getElementById('__folio_ui_root__');
            let previousUIRootVisibility = '';
            if (uiRoot) {
                previousUIRootVisibility = uiRoot.style.visibility || '';
                uiRoot.style.visibility = 'hidden';
            }
            return previousUIRootVisibility;
        })()
        """

        webView.evaluateJavaScript(injectStyleScript, in: nil, in: WebEditorViewController.editorContentWorld) { [weak webView] evalResult in
            let visibilityResult = try? evalResult.get()
            let previousVisibility = (visibilityResult as? String) ?? ""

            var didRestore = false
            func restoreTransparentState() {
                guard !didRestore else { return }
                didRestore = true

                webView?.setValue(originalDrawsBackground, forKey: "drawsBackground")

                let visibilityStatement = previousVisibility.isEmpty
                    ? "uiRoot.style.removeProperty('visibility');"
                    : "uiRoot.style.visibility = '\(previousVisibility)';"

                let cleanupScript = """
                (() => {
                    const style = document.getElementById('__folio_transparent_export__');
                    if (style) {
                        style.remove();
                    }
                    const uiRoot = document.getElementById('__folio_ui_root__');
                    if (uiRoot) {
                        \(visibilityStatement)
                    }
                })()
                """
                webView?.evaluateJavaScript(cleanupScript, in: nil, in: WebEditorViewController.editorContentWorld, completionHandler: nil)
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(60)) { [weak webView] in
                guard let activeWebView = webView else {
                    restoreTransparentState()
                    callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed("WebView was deallocated during export.")))
                    return
                }

                let zoom = max(0.1, Double(activeWebView.pageZoom))
                let config = WKSnapshotConfiguration()
                config.rect = CGRect(
                    x: elementRect.origin.x * zoom,
                    y: elementRect.origin.y * zoom,
                    width: elementRect.size.width * zoom,
                    height: elementRect.size.height * zoom
                )
                config.snapshotWidth = NSNumber(value: Double(elementRect.width * clampedScale))

                activeWebView.takeSnapshot(with: config) { image, error in
                    restoreTransparentState()

                    if let error = error {
                        callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed(error.localizedDescription)))
                        return
                    }

                    guard let image = image else {
                        callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.snapshotFailed("Snapshot returned empty image.")))
                        return
                    }

                    guard let pngData = encodeImageToPNG(image) else {
                        callCompletionOnMain(completion, result: .failure(WebSnapshotExportError.pngEncodingFailed))
                        return
                    }

                    do {
                        try pngData.write(to: destinationURL, options: .atomic)
                        callCompletionOnMain(completion, result: .success(()))
                    } catch {
                        callCompletionOnMain(completion, result: .failure(error))
                    }
                }
            }
        }
    }

    // MARK: - Private Helpers

    private static func callCompletionOnMain(
        _ completion: @escaping (Result<Void, Error>) -> Void,
        result: Result<Void, Error>
    ) {
        if Thread.isMainThread {
            completion(result)
        } else {
            DispatchQueue.main.async {
                completion(result)
            }
        }
    }

    private static func encodeImageToPNG(_ image: NSImage) -> Data? {
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let bitmapRep = NSBitmapImageRep(cgImage: cgImage)
            if let data = bitmapRep.representation(using: .png, properties: [:]) {
                return data
            }
        }
        if let tiffData = image.tiffRepresentation,
           let bitmapRep = NSBitmapImageRep(data: tiffData),
           let data = bitmapRep.representation(using: .png, properties: [:]) {
            return data
        }
        return nil
    }
}

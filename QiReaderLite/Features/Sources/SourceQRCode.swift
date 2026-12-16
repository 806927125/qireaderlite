import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins
import AVFoundation
import UniformTypeIdentifiers

/// ⭐⭐⭐ **书源二维码分享**（2026-12-16 用户拍板 · 批4）⭐⭐⭐
///
/// 一台手机展示二维码，另一台扫一下就导入 —— 不用发文件、不用贴链接。
///   · 生成：CIQRCodeGenerator（ECC L，二进制容量上限 2953 字节 ⇒ 超限提示改用文件分享）
///   · 扫码：AVCaptureMetadataOutput（相机）+ CIDetector（相册图片兜底，模拟器/无相机也能用）
///   · 导入：扫到的 JSON 走 SourcesView 已有的 importData 同一条路（BookSourceParser.parse）
enum SourceQRCode {
    /// QR Version 40 · ECC L 的二进制容量（字节）。超过就装不下，别硬塞。
    static let maxBytes = 2953

    /// 书源 → 二维码载荷（优先原始 JSON，字段全；没有原档退回编码器）
    static func payload(for s: BookSource) -> Data? {
        if let raw = SourceRawArchive.raw(for: s.bookSourceUrl),
           let d = try? JSONSerialization.data(withJSONObject: raw) {
            return d
        }
        return try? AppEncoder.encode([s])
    }

    /// 载荷 → 二维码图（nearest 放大，边缘锐利不糊）
    static func image(from data: Data, pointSize: CGFloat = 260) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "L"
        guard let ci = filter.outputImage else { return nil }
        let scale = pointSize / ci.extent.width
        let scaled = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// 图片识码兜底：相册里的二维码截图也能导（CIDetector，不需要相机）
    static func decode(image: UIImage) -> String? {
        guard let ci = CIImage(image: image) else { return nil }
        let detector = CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                  options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let features = detector?.features(in: ci) ?? []
        for f in features {
            if let qr = f as? CIQRCodeFeature, let msg = qr.messageString, !msg.isEmpty {
                return msg
            }
        }
        return nil
    }
}

// MARK: - 展示二维码（书源详情面板 → 二维码）

struct SourceQRCodeSheet: View {
    let source: BookSource
    @Environment(\.dismiss) private var dismiss
    @State private var shareImage: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if let data = SourceQRCode.payload(for: source) {
                    if data.count > SourceQRCode.maxBytes {
                        // 超限：QR 装不下 ⇒ 明确指路，不给一张扫不出来的废码
                        EmptyHint(icon: "qrcode", title: "这个源太大，二维码装不下",
                                  subtitle: "书源 JSON \(data.count) 字节，超过二维码容量 \(SourceQRCode.maxBytes) 字节。请用「分享」发 JSON 文件。")
                            .padding(.top, 40)
                    } else if let img = SourceQRCode.image(from: data) {
                        Image(uiImage: img)
                            .interpolation(.none)
                            .resizable()
                            .frame(width: 260, height: 260)
                            .padding(14)
                            .background(.white, in: RoundedRectangle(cornerRadius: 18))
                            .cardAppear(0)
                        Text(source.bookSourceName.isEmpty ? "(未命名)" : source.bookSourceName)
                            .font(.system(size: 15, weight: .semibold, design: .serif))
                            .foregroundStyle(Theme.ink)
                        Text("另一台手机：书源页 → 右上角 + → 扫码导入")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                        Button {
                            shareImage = img
                        } label: {
                            Label("分享二维码图片", systemImage: "square.and.arrow.up")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(Theme.ink)
                                .padding(.horizontal, 16)
                                .frame(height: 38)
                                .glassCapsule()
                        }
                        .buttonStyle(Pressable())
                    } else {
                        EmptyHint(icon: "qrcode", title: "二维码生成失败")
                    }
                } else {
                    EmptyHint(icon: "qrcode", title: "这个源序列化不出来",
                              subtitle: "请用「分享」导出 JSON 文件")
                }
                Spacer(minLength: 0)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("二维码分享")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(isPresented: Binding(
                get: { shareImage != nil },
                set: { if !$0 { shareImage = nil } })) {
                if let img = shareImage { ShareSheet(items: [img]) }
            }
        }
    }
}

// MARK: - 扫码导入（书源页 → 扫码导入）

struct SourceScanSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// 扫到内容 ⇒ 交给外面走 importData（与链接/文件导入同一条路）
    let onPayload: (Data) -> Void
    @State private var denied = false
    @State private var hint = "把书源二维码放进框里"
    @State private var handled = false

    var body: some View {
        NavigationStack {
            ZStack {
                if denied {
                    EmptyHint(icon: "camera.fill", title: "没有相机权限",
                              subtitle: "到系统设置里打开相机权限，或者用下面的「从相册识码」选二维码截图")
                        .padding(.top, 60)
                } else {
                    QRScannerRepresentable(onFound: { text in handle(text) },
                                           onDenied: { denied = true })
                        .ignoresSafeArea(edges: .bottom)
                    // 取景框
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(.white.opacity(0.85), lineWidth: 2)
                        .frame(width: 230, height: 230)
                        .allowsHitTesting(false)
                }
                VStack {
                    Spacer()
                    Text(hint)
                        .font(.system(size: 13))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.55), in: Capsule())
                    Button { pickFromPhotos() } label: {
                        Label("从相册识码", systemImage: "photo.on.rectangle")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .frame(height: 38)
                            .background(.black.opacity(0.55), in: Capsule())
                    }
                    .buttonStyle(Pressable())
                    .padding(.bottom, 26)
                }
            }
            .navigationTitle("扫码导入书源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func handle(_ text: String) {
        guard !handled else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{") || trimmed.hasPrefix("[") else {
            hint = "这不是书源 JSON，换一张码"
            return
        }
        handled = true
        onPayload(Data(trimmed.utf8))
        dismiss()
    }

    /// 相册兜底：选一张二维码截图 ⇒ CIDetector 识码（无相机/模拟器也能用）
    private func pickFromPhotos() {
        FilePicker.present(types: [.image], allowsMultiple: false, onPick: { urls in
            guard let u = urls.first, let img = UIImage(contentsOfFile: u.path) else {
                hint = "图片读不出来"
                return
            }
            if let text = SourceQRCode.decode(image: img) {
                handle(text)
            } else {
                hint = "图里没找到二维码"
            }
        })
    }
}

/// 相机扫码（AVCaptureSession + AVCaptureMetadataOutput 的 SwiftUI 壳）
private struct QRScannerRepresentable: UIViewControllerRepresentable {
    let onFound: (String) -> Void
    let onDenied: () -> Void

    func makeUIViewController(context: Context) -> QRScannerViewController {
        let vc = QRScannerViewController()
        vc.onFound = onFound
        vc.onDenied = onDenied
        return vc
    }

    func updateUIViewController(_ vc: QRScannerViewController, context: Context) {}
}

private final class QRScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onFound: ((String) -> Void)?
    var onDenied: (() -> Void)?
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            start()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] ok in
                DispatchQueue.main.async {
                    if ok { self?.start() } else { self?.onDenied?() }
                }
            }
        default:
            onDenied?()
        }
    }

    private func start() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            onDenied?()
            return
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { onDenied?(); return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.frame = view.bounds
        layer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(layer)
        preview = layer

        DispatchQueue.global(qos: .userInitiated).async { [session] in
            session.startRunning()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        DispatchQueue.global(qos: .userInitiated).async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput,
                        didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        for obj in metadataObjects {
            if let code = obj as? AVMetadataMachineReadableCodeObject,
               code.type == .qr, let text = code.stringValue {
                onFound?(text)
                return
            }
        }
    }
}
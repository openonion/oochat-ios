import AVFoundation
import ImageIO
import PhotosUI
import SharedCore
import SwiftUI
import Vision
import VisionKit

/// "Scan QR code" for adding an agent (F15CCAKE-48).
/// Offers the camera (on a real device) and choosing a QR image from Photos (works everywhere, including the Simulator).
struct QRScanButton: View {
    let onAddress: (String) -> Void
    let onError: (String) -> Void

    @State private var choosingSource = false
    @State private var showingCamera = false
    @State private var showingPhotos = false
    @State private var photo: PhotosPickerItem?

    private var cameraSupported: Bool { DataScannerViewController.isSupported }

    var body: some View {
        Button { choosingSource = true } label: {
            Label("Scan QR code", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 12))
        .tint(OOChatStyle.green)
        .accessibilityIdentifier("scanQRCode")
        .confirmationDialog("Scan QR code", isPresented: $choosingSource, titleVisibility: .visible) {
            Button("Use Camera") { Task { await openCamera() } }
            Button("Choose from Photos") { showingPhotos = true }
            Button("Cancel", role: .cancel) {}
        }
        .photosPicker(isPresented: $showingPhotos, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task { await read(item) }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraScannerView { text in
                showingCamera = false
                handle(text: text)
            } onCancel: { showingCamera = false }
        }
    }

    private func openCamera() async {
        guard cameraSupported else { onError(AgentQRCode.ScanError.cameraUnavailable.message); return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: showingCamera = true
        case .notDetermined:
            if await AVCaptureDevice.requestAccess(for: .video) { showingCamera = true }
            else { onError(AgentQRCode.ScanError.cameraDenied.message) }
        default: onError(AgentQRCode.ScanError.cameraDenied.message)
        }
    }

    private func read(_ item: PhotosPickerItem) async {
        let data: Data
        do {
            guard let loaded = try await item.loadTransferable(type: Data.self) else {
                print("[QR] Photos item returned no data, types: \(item.supportedContentTypes)")
                onError(AgentQRCode.ScanError.unreadableImage.message); return
            }
            data = loaded
        } catch {
            print("[QR] Loading the photo failed: \(error)")
            onError(AgentQRCode.ScanError.unreadableImage.message); return
        }
        guard let image = Self.cgImage(from: data) else {
            print("[QR] Could not decode \(data.count) bytes as an image")
            onError(AgentQRCode.ScanError.unreadableImage.message); return
        }
        switch AgentQRCode.address(in: image) {
        case .success(let address): onAddress(address)
        case .failure(let error): onError(error.message)
        }
    }

    /// Decodes PNG, JPEG, HEIC, etc. ImageIO handles more formats than UIImage.cgImage,
    /// which is nil for some images backed by CIImage.
    private static func cgImage(from data: Data) -> CGImage? {
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            return image
        }
        return UIImage(data: data)?.cgImage
    }

    private func handle(text: String) {
        if let address = AgentQRCode.address(from: text) { onAddress(address) }
        else { onError(AgentQRCode.ScanError.notAnAgentAddress.message) }
    }
}

/// Full-screen camera that reports the first QR code it sees.
private struct CameraScannerView: View {
    let onScan: (String) -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            DataScanner(onScan: onScan)
                .ignoresSafeArea()
                .navigationTitle("Scan QR code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: onCancel) } }
        }
    }
}

private struct DataScanner: UIViewControllerRepresentable {
    let onScan: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: DataScannerViewController, coordinator: Coordinator) {
        controller.stopScanning()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void
        private var done = false
        init(onScan: @escaping (String) -> Void) { self.onScan = onScan }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let code) = item, let text = code.payloadStringValue {
                    done = true
                    onScan(text)
                    return
                }
            }
        }
    }
}

// A quick look at yourself before a call. The camera only runs after you
// press the button, and stops when the island closes. Nothing is recorded.

import AppKit
import AVFoundation
import SwiftUI

// Camera calls can block, so they run on their own queue.
final class Camera: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "myisland.camera")

    func start(_ finished: @escaping @Sendable (Bool) -> Void) {
        queue.async {
            if self.session.inputs.isEmpty {
                guard let device = AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: device),
                      self.session.canAddInput(input) else {
                    finished(false)
                    return
                }
                self.session.addInput(input)
            }
            self.session.startRunning()
            finished(self.session.isRunning)
        }
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }
}

final class MirrorFeature: Feature {
    @Published private(set) var isOn = false
    @Published private(set) var message = "See yourself before a call."
    let camera = Camera()

    init() {
        super.init(id: "mirror", name: "Mirror", icon: "person.crop.square",
                   summary: "Check yourself on camera before a call", tint: .mint, onByDefault: false)
    }

    override func stop() { turnOff() }
    override func islandClosed() { turnOff() }

    override var usesNotch: Bool { false }

    override func page() -> AnyView {
        AnyView(MirrorPage(feature: self))
    }

    func turnOn() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run()
        case .notDetermined:
            NSApplication.shared.activate(ignoringOtherApps: true)
            AVCaptureDevice.requestAccess(for: .video) { @Sendable [weak self] allowed in
                Task { @MainActor in
                    if allowed && self?.islandIsOpen == true { self?.run() }
                }
            }
        default:
            let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
            if let url = URL(string: address) { NSWorkspace.shared.open(url) }
        }
    }

    func turnOff() {
        isOn = false
        camera.stop()
    }

    private func run() {
        isOn = true
        camera.start { [weak self] worked in
            Task { @MainActor in self?.started(worked) }
        }
    }

    private func started(_ worked: Bool) {
        if !worked {
            isOn = false
            message = "No camera found."
        } else if !isOn {
            camera.stop()       // closed while the camera was starting
        }
    }
}

struct MirrorPage: View {
    @ObservedObject var feature: MirrorFeature

    var body: some View {
        if feature.isOn {
            HStack(spacing: 16) {
                CameraPreview(session: feature.camera.session)
                    .frame(width: 208, height: 117)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .accessibilityLabel("Camera preview")
                Spacer()
                PillButton(title: "Turn Off") { feature.turnOff() }.frame(width: 104)
            }
        } else {
            MessagePage(icon: "person.crop.square", title: "Mirror", detail: feature.message,
                        buttonTitle: "Turn On") { feature.turnOn() }
        }
    }
}

final class CameraLayerView: NSView {
    let preview: AVCaptureVideoPreviewLayer

    init(session: AVCaptureSession) {
        preview = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        preview.videoGravity = .resizeAspectFill
        layer = preview
        wantsLayer = true
    }

    required init?(coder: NSCoder) { return nil }

    func flip() {
        guard let connection = preview.connection, connection.isVideoMirroringSupported else { return }
        connection.automaticallyAdjustsVideoMirroring = false
        connection.isVideoMirrored = true
    }

    override func layout() {
        super.layout()
        flip()
    }
}

struct CameraPreview: NSViewRepresentable {
    var session: AVCaptureSession

    func makeNSView(context: Context) -> CameraLayerView { CameraLayerView(session: session) }

    func updateNSView(_ view: CameraLayerView, context: Context) { view.flip() }
}

import QuickLook
import RealityKit
import SwiftUI
import UIKit

struct ContentView: View {
    @State private var model = ScanModel()
    @State private var preview: URL?

    var body: some View {
        Group {
            switch model.phase {
            case .home:
                home
            case .scanning:
                if let session = model.session {
                    ScanView(session: session, onCancel: model.reset)
                }
            case .building(let fraction):
                VStack(spacing: 16) {
                    ProgressView(value: fraction)
                    Text("Building the 3D model: \(Int(fraction * 100))%")
                    Text("Keep the app open.").foregroundStyle(.secondary)
                }
                .padding(32)
            case .done(let url):
                VStack(spacing: 16) {
                    Text("Your model is ready").font(.title2.bold())
                    Button("View in 3D") { preview = url }
                        .buttonStyle(.borderedProminent)
                    ShareLink("Save or share", item: url)
                    Button("New scan", action: model.reset)
                }
            case .failed(let message):
                VStack(spacing: 16) {
                    Text("That didn't work").font(.title2.bold())
                    Text(message)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                    Button("Start over", action: model.reset)
                        .buttonStyle(.borderedProminent)
                }
                .padding(32)
            }
        }
        .quickLookPreview($preview)
        .onChange(of: isBusy) { _, busy in
            UIApplication.shared.isIdleTimerDisabled = busy
        }
    }

    private var isBusy: Bool {
        switch model.phase {
        case .scanning, .building: return true
        default: return false
        }
    }

    private var home: some View {
        VStack(spacing: 16) {
            Image(systemName: "cube.transparent").font(.system(size: 72))
            Text("Scan to Print").font(.largeTitle.bold())
            if model.isSupported {
                Text("Put a matte object on a table with good light and room to walk around it.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                Button("Start scan", action: model.startScan)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            } else {
                Text("This iPhone can't run Apple's object scanning. It needs a Pro model, 12 Pro or newer.")
                    .multilineTextAlignment(.center)
            }
        }
        .padding(32)
    }
}

struct ScanView: View {
    let session: ObjectCaptureSession
    let onCancel: () -> Void
    @State private var missedObject = false

    var body: some View {
        ObjectCaptureView(session: session)
            .ignoresSafeArea()
            .overlay(alignment: .topLeading) {
                Button("Cancel", action: onCancel)
                    .buttonStyle(.bordered)
                    .padding()
            }
            .overlay(alignment: .bottom) {
                controls.padding(.bottom, 32)
            }
    }

    @ViewBuilder
    private var controls: some View {
        VStack(spacing: 12) {
            switch session.state {
            case .ready:
                hint(missedObject ? "No object found. Move closer and try again." : "Point the dot at your object.")
                Button("Continue") { missedObject = !session.startDetecting() }
                    .buttonStyle(.borderedProminent)
            case .detecting:
                hint("Drag the box so it fits around the object.")
                HStack {
                    Button("Back") { session.resetDetection() }.buttonStyle(.bordered)
                    Button("Start capture") { session.startCapturing() }
                        .buttonStyle(.borderedProminent)
                }
            case .capturing:
                if session.userCompletedScanPass {
                    hint("Full circle done. Go around again from a different height, or finish.")
                    HStack {
                        Button("Go around again") { session.beginNewScanPass() }
                            .buttonStyle(.bordered)
                        Button("Finish") { session.finish() }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    hint("Walk slowly around it. Photos are automatic: \(session.numberOfShotsTaken)")
                }
            case .finishing:
                hint("Saving photos…")
            default:
                ProgressView()
            }
        }
        .controlSize(.large)
        .padding(.horizontal)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .multilineTextAlignment(.center)
            .padding(12)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}

import Foundation
import Observation
import RealityKit
import SwiftUI // ObjectCaptureSession only exists when RealityKit and SwiftUI are both imported

/// Runs one scan: guided photo capture, then building the 3D model on the phone.
@MainActor
@Observable
final class ScanModel {
    enum Phase {
        case home
        case scanning
        case building(Double)
        case done(URL)
        case failed(String)
    }

    private(set) var phase: Phase = .home
    private(set) var session: ObjectCaptureSession?
    private var scanFolder: URL?
    private var watcher: Task<Void, Never>?
    private var builder: Task<Void, Never>?

    var isSupported: Bool {
        ObjectCaptureSession.isSupported && PhotogrammetrySession.isSupported
    }

    func startScan() {
        reset()
        do {
            let folder = URL.documentsDirectory
                .appending(path: "Scans")
                .appending(path: UUID().uuidString)
            let images = folder.appending(path: "Images")
            let checkpoints = folder.appending(path: "Checkpoints")
            for url in [images, checkpoints] {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            }
            scanFolder = folder

            var configuration = ObjectCaptureSession.Configuration()
            configuration.checkpointDirectory = checkpoints

            let newSession = ObjectCaptureSession()
            newSession.start(imagesDirectory: images, configuration: configuration)
            session = newSession
            phase = .scanning
            watch(newSession)
        } catch {
            phase = .failed("Couldn't start the scan: \(error.localizedDescription)")
        }
    }

    func reset() {
        watcher?.cancel()
        builder?.cancel()
        session?.cancel()
        session = nil
        phase = .home
    }

    private func watch(_ watched: ObjectCaptureSession) {
        watcher = Task { [weak self] in
            for await state in watched.stateUpdates {
                guard let self, !Task.isCancelled else { return }
                switch state {
                case .completed:
                    // Let go of the camera first; building needs the memory.
                    self.session = nil
                    self.buildModel()
                    return
                case .failed(let error):
                    self.session = nil
                    self.phase = .failed("The scan stopped: \(error)")
                    return
                default:
                    break
                }
            }
        }
    }

    private func buildModel() {
        guard let folder = scanFolder else { return }
        phase = .building(0)
        builder = Task { [weak self] in
            do {
                let output = folder.appending(path: "model.usdz")
                var configuration = PhotogrammetrySession.Configuration()
                configuration.checkpointDirectory = folder.appending(path: "Checkpoints")
                let photogrammetry = try PhotogrammetrySession(
                    input: folder.appending(path: "Images"),
                    configuration: configuration
                )
                try photogrammetry.process(requests: [.modelFile(url: output)])

                for try await message in photogrammetry.outputs {
                    if Task.isCancelled {
                        photogrammetry.cancel()
                        return
                    }
                    switch message {
                    case .requestProgress(_, let fraction):
                        self?.phase = .building(fraction)
                    case .requestError(_, let error):
                        self?.phase = .failed("Couldn't build the model: \(error)")
                        return
                    case .processingComplete:
                        self?.phase = .done(output)
                        return
                    default:
                        break
                    }
                }
            } catch {
                if !Task.isCancelled {
                    self?.phase = .failed("Couldn't build the model: \(error)")
                }
            }
        }
    }
}

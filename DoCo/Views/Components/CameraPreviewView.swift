//======================================================================
// MARK: - CameraPreviewView.swift
// Function: Simple Camera View
// Overview: Standard camera with capture functionality
//======================================================================

import SwiftUI
import AVFoundation
import UIKit

struct CameraPreviewView: View {
    @Binding var capturedImage: UIImage?
    @Environment(\.dismiss) private var dismiss
    @State private var cameraPosition: AVCaptureDevice.Position = .back

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            CameraPreview(capturedImage: $capturedImage, position: cameraPosition)
                .ignoresSafeArea()

            // 正方形の撮影ガイド: 投稿は中央スクエアに切り抜かれるため、
            // 実際に投稿される範囲だけを明るく見せ、範囲外を暗くマスクする。
            // これがないと「撮ったときの見た目と投稿結果が違う」齟齬になる
            // （TestFlightフィードバック）。
            GeometryReader { geo in
                let side = min(geo.size.width, geo.size.height)
                let squareRect = CGRect(
                    x: (geo.size.width - side) / 2,
                    y: (geo.size.height - side) / 2,
                    width: side,
                    height: side
                )
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: geo.size))
                    path.addRect(squareRect)
                }
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                .overlay(
                    Rectangle()
                        .stroke(Color.white.opacity(0.6), lineWidth: 1)
                        .frame(width: side, height: side)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                )
                .allowsHitTesting(false)
            }
            .ignoresSafeArea()

            VStack {
                HStack {
                    // 閉じるボタン
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(12)
                            .background(Color.black.opacity(0.5))
                            .clipShape(Circle())
                    }
                    .padding([.top, .leading], 16)

                    Spacer()

                    // カメラ切り替えボタン
                    Button(action: {
                        cameraPosition = (cameraPosition == .back) ? .front : .back
                        NotificationCenter.default.post(name: NSNotification.Name("SwitchCamera"), object: cameraPosition)
                    }) {
                        Image(systemName: "arrow.triangle.2.circlepath.camera")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(12)
                            .background(Color.black.opacity(0.5))
                            .clipShape(Circle())
                    }
                    .padding([.top, .trailing], 16)
                }

                Spacer()

                // 撮影ボタン
                Button(action: {
                    NotificationCenter.default.post(name: NSNotification.Name("CapturePhoto"), object: nil)
                }) {
                    ZStack {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 70, height: 70)
                        Circle()
                            .stroke(Color.white, lineWidth: 4)
                            .frame(width: 80, height: 80)
                    }
                }
                .padding(.bottom, 50)
            }
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    @Binding var capturedImage: UIImage?
    var position: AVCaptureDevice.Position = .back

    class Coordinator: NSObject, AVCapturePhotoCaptureDelegate {
        var parent: CameraPreview
        var captureSession: AVCaptureSession?
        var photoOutput: AVCapturePhotoOutput?
        var previewLayer: AVCaptureVideoPreviewLayer?
        var currentPosition: AVCaptureDevice.Position = .back

        init(_ parent: CameraPreview) {
            self.parent = parent
            self.currentPosition = parent.position
            super.init()

            NotificationCenter.default.addObserver(
                self,
                selector: #selector(capturePhoto),
                name: NSNotification.Name("CapturePhoto"),
                object: nil
            )
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleSwitchCamera(_:)),
                name: NSNotification.Name("SwitchCamera"),
                object: nil
            )
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
            captureSession?.stopRunning()
        }

        @objc func capturePhoto() {
            guard let photoOutput = photoOutput else { return }

            var settings = AVCapturePhotoSettings()
            if photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            }
            settings.flashMode = .off

            photoOutput.capturePhoto(with: settings, delegate: self)
        }

        func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
            guard error == nil,
                  let imageData = photo.fileDataRepresentation(),
                  let image = UIImage(data: imageData) else { return }

            DispatchQueue.main.async {
                self.parent.capturedImage = image
            }
        }

        @objc func handleSwitchCamera(_ note: Notification) {
            guard let newPos = note.object as? AVCaptureDevice.Position else { return }
            currentPosition = newPos
            switchCamera(to: newPos)
        }

        func setupCamera(for view: UIView, position: AVCaptureDevice.Position = .back) {
            currentPosition = position

            let authStatus = AVCaptureDevice.authorizationStatus(for: .video)

            switch authStatus {
            case .authorized:
                break
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                    if granted {
                        DispatchQueue.main.async {
                            self?.setupCamera(for: view, position: position)
                        }
                    }
                }
                return
            default:
                return
            }

            let captureSession = AVCaptureSession()
            captureSession.sessionPreset = .photo

            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
                  let input = try? AVCaptureDeviceInput(device: device),
                  captureSession.canAddInput(input) else { return }

            captureSession.addInput(input)

            let photoOutput = AVCapturePhotoOutput()
            guard captureSession.canAddOutput(photoOutput) else { return }
            captureSession.addOutput(photoOutput)

            self.captureSession = captureSession
            self.photoOutput = photoOutput

            let previewLayer = AVCaptureVideoPreviewLayer(session: captureSession)
            previewLayer.videoGravity = .resizeAspectFill
            previewLayer.frame = view.bounds
            view.layer.addSublayer(previewLayer)
            self.previewLayer = previewLayer

            DispatchQueue.global(qos: .userInitiated).async {
                captureSession.startRunning()
            }
        }

        func updatePreviewLayer(for view: UIView) {
            DispatchQueue.main.async {
                self.previewLayer?.frame = view.bounds
            }
        }

        func switchCamera(to position: AVCaptureDevice.Position) {
            guard let session = captureSession else { return }

            DispatchQueue.global(qos: .userInitiated).async {
                session.beginConfiguration()

                for input in session.inputs {
                    session.removeInput(input)
                }

                if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
                   let newInput = try? AVCaptureDeviceInput(device: device),
                   session.canAddInput(newInput) {
                    session.addInput(newInput)
                }

                session.commitConfiguration()
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        context.coordinator.setupCamera(for: view, position: position)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.updatePreviewLayer(for: uiView)
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.captureSession?.stopRunning()
        coordinator.previewLayer?.removeFromSuperlayer()
    }
}

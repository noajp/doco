//======================================================================
// MARK: - AvatarCropView.swift
// Purpose: Circle crop view for avatar images with drag and pinch gestures
// Path: DoCo/Views/Profile/AvatarCropView.swift
//======================================================================

import SwiftUI

struct AvatarCropView: View {
    let image: UIImage
    let onCropped: (UIImage) -> Void
    let onCancel: () -> Void

    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    private let cropSize: CGFloat = 280

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 24) {
                Text("Move and Scale")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)

                Spacer()

                // Crop area
                ZStack {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .scaleEffect(scale)
                        .offset(offset)
                        .frame(width: cropSize, height: cropSize)
                        .clipShape(Circle())
                        .gesture(
                            DragGesture()
                                .onChanged { value in
                                    offset = CGSize(
                                        width: lastOffset.width + value.translation.width,
                                        height: lastOffset.height + value.translation.height
                                    )
                                }
                                .onEnded { _ in
                                    lastOffset = offset
                                    clampOffset()
                                }
                        )
                        .gesture(
                            MagnifyGesture()
                                .onChanged { value in
                                    let newScale = lastScale * value.magnification
                                    scale = min(max(newScale, 1.0), 5.0)
                                }
                                .onEnded { _ in
                                    lastScale = scale
                                    clampOffset()
                                }
                        )

                    // Circle border overlay
                    Circle()
                        .stroke(Color.white.opacity(0.6), lineWidth: 2)
                        .frame(width: cropSize, height: cropSize)
                }

                Spacer()

                // Buttons
                HStack(spacing: 40) {
                    Button("Cancel") {
                        onCancel()
                    }
                    .foregroundColor(.white.opacity(0.7))
                    .font(.system(size: 16))

                    Spacer()

                    Button("Choose") {
                        let cropped = cropImage()
                        onCropped(cropped)
                    }
                    .foregroundColor(.white)
                    .font(.system(size: 16, weight: .semibold))
                }
                .padding(.horizontal, 30)
                .padding(.bottom, 20)
            }
            .padding(.top, 20)
        }
    }

    private func clampOffset() {
        let imageSize = imageDisplaySize()
        let scaledWidth = imageSize.width * scale
        let scaledHeight = imageSize.height * scale
        let maxX = max(0, (scaledWidth - cropSize) / 2)
        let maxY = max(0, (scaledHeight - cropSize) / 2)

        withAnimation(.easeOut(duration: 0.2)) {
            offset = CGSize(
                width: min(max(offset.width, -maxX), maxX),
                height: min(max(offset.height, -maxY), maxY)
            )
        }
        lastOffset = offset
    }

    private func imageDisplaySize() -> CGSize {
        let aspect = image.size.width / image.size.height
        if aspect > 1 {
            // Landscape
            return CGSize(width: cropSize * aspect, height: cropSize)
        } else {
            // Portrait or square
            return CGSize(width: cropSize, height: cropSize / aspect)
        }
    }

    private func cropImage() -> UIImage {
        // EXIF回転を実ピクセルへ正規化してから切り抜く。生のcgImageは回転前の
        // ピクセル並びのため、表示座標で計算したcropRectをそのまま適用すると
        // 切り抜き位置がズレ、向き情報も失われてアイコンが横向きになる
        // （スマホカメラの写真をアバターに設定すると横になるバグの原因）。
        // fixOrientation後のsizeは表示上のsizeと同一なので座標計算は不変。
        let normalized = image.fixOrientation()
        let imageSize = normalized.size
        let displaySize = imageDisplaySize()
        let scaledDisplayWidth = displaySize.width * scale
        let scaledDisplayHeight = displaySize.height * scale

        // Calculate the visible crop rect in image coordinates
        let scaleX = imageSize.width / scaledDisplayWidth
        let scaleY = imageSize.height / scaledDisplayHeight

        let centerX = imageSize.width / 2 - offset.width * scaleX
        let centerY = imageSize.height / 2 - offset.height * scaleY
        let cropSizeInImage = cropSize * scaleX

        let cropRect = CGRect(
            x: centerX - cropSizeInImage / 2,
            y: centerY - cropSizeInImage / 2,
            width: cropSizeInImage,
            height: cropSizeInImage
        ).intersection(CGRect(origin: .zero, size: imageSize))

        guard let cgImage = normalized.cgImage?.cropping(to: cropRect) else {
            return normalized
        }

        let outputSize: CGFloat = 400
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: outputSize, height: outputSize))
        return renderer.image { context in
            UIImage(cgImage: cgImage).draw(in: CGRect(origin: .zero, size: CGSize(width: outputSize, height: outputSize)))
        }
    }
}

//======================================================================
// MARK: - UIImage+Extensions.swift
// Purpose: UIImage extensions for image processing
// Path: DoCo/Extensions/UIImage+Extensions.swift
//======================================================================

import UIKit

extension UIImage {
    /// Fixes the image orientation by redrawing the image correctly
    func fixOrientation() -> UIImage {
        // If the image is already in the correct orientation, return it as is
        if imageOrientation == .up {
            return self
        }
        
        // Create a bitmap graphics context
        UIGraphicsBeginImageContextWithOptions(size, false, scale)
        defer { UIGraphicsEndImageContext() }
        
        // Draw the image with the correct orientation
        draw(in: CGRect(origin: .zero, size: size))
        
        // Get the corrected image from the context
        return UIGraphicsGetImageFromCurrentImageContext() ?? self
    }

    /// Center-square crop that is safe for EXIF-oriented photos (camera shots).
    /// Normalizes the orientation into actual pixels FIRST, then crops in pixel
    /// space. Cropping the raw cgImage with a rect computed from the
    /// orientation-adjusted `size` (the previous approach) selected the wrong
    /// region on rotated photos and produced sideways/mis-cropped uploads.
    func croppedToSquare() -> UIImage {
        let normalized = fixOrientation()
        guard let cg = normalized.cgImage else { return normalized }

        let width = cg.width
        let height = cg.height
        let side = min(width, height)
        let cropRect = CGRect(
            x: (width - side) / 2,
            y: (height - side) / 2,
            width: side,
            height: side
        )

        guard let cropped = cg.cropping(to: cropRect) else { return normalized }
        return UIImage(cgImage: cropped, scale: normalized.scale, orientation: .up)
    }
}
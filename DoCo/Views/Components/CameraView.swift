import SwiftUI
import UIKit

struct CameraView: UIViewControllerRepresentable {
    @Binding var selectedImageData: Data?
    @Environment(\.dismiss) private var dismiss
    
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.delegate = context.coordinator
        picker.sourceType = .camera
        picker.allowsEditing = true
        return picker
    }
    
    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraView
        
        init(_ parent: CameraView) {
            self.parent = parent
        }
        
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey : Any]) {
            let logger = SecureLogger.shared
            var selectedImage: UIImage?

            if let editedImage = info[.editedImage] as? UIImage {
                selectedImage = editedImage
                logger.debug("CameraView - Using edited image")
            } else if let originalImage = info[.originalImage] as? UIImage {
                selectedImage = originalImage
                logger.debug("CameraView - Using original image")
            }

            if let image = selectedImage {
                // EXIF回転を実ピクセルへ正規化してから保存（横向き化防止）
                let imageData = image.fixOrientation().jpegData(compressionQuality: 0.8)
                logger.debug("CameraView - Image selected, size: \(imageData?.count ?? 0) bytes")

                // メインスレッドで状態更新
                DispatchQueue.main.async {
                    logger.debug("CameraView - Setting selectedImageData")
                    self.parent.selectedImageData = imageData
                    logger.debug("CameraView - Dismissing camera view")
                    self.parent.dismiss()
                }
            } else {
                logger.warning("CameraView - No image found in info")
                parent.dismiss()
            }
        }
        
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
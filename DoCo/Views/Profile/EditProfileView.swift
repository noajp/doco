//======================================================================
// MARK: - EditProfileView.swift
// Function: Profile Editing View
// Overview: Full-screen profile editor with header banner, avatar, display name, and bio
// Processing: Load current profile → Allow header/avatar editing → Validate input → Save to Supabase → Dismiss
//======================================================================
import SwiftUI
import PhotosUI
import UIKit

struct EditProfileView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = MyPageViewModel()
    @EnvironmentObject var authManager: AuthManager

    @State private var displayName = ""
    @State private var bio = ""
    @State private var isLoading = false
    @State private var errorMessage = ""
    @State private var showError = false

    // Avatar photo picker
    @State private var selectedAvatarItem: PhotosPickerItem?
    @State private var localAvatarImage: UIImage?
    @State private var showingAvatarCrop = false
    @State private var avatarToCrop: UIImage?

    // Header photo picker
    @State private var selectedHeaderItem: PhotosPickerItem?
    @State private var localHeaderImage: UIImage?

    // Input limits
    private let maxDisplayNameLength = 30
    private let maxBioLength = 150

    // Layout constants
    private let headerHeight: CGFloat = 200

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 0) {
                    // MARK: - Header + Avatar Section
                    ZStack(alignment: .bottomLeading) {
                        // Header banner image
                        PhotosPicker(selection: $selectedHeaderItem,
                                   matching: .images,
                                   photoLibrary: .shared()) {
                            ZStack {
                                if let image = localHeaderImage {
                                    Image(uiImage: image)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(height: headerHeight)
                                        .clipped()
                                } else if let headerUrl = viewModel.userProfile?.headerImageUrl,
                                          let url = URL(string: headerUrl) {
                                    AsyncImage(url: url) { image in
                                        image
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                            .frame(height: headerHeight)
                                            .clipped()
                                    } placeholder: {
                                        headerPlaceholder
                                    }
                                } else {
                                    headerPlaceholder
                                }

                                // Camera icon overlay
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 24))
                                    .foregroundColor(.white)
                                    .padding(12)
                                    .background(Color.black.opacity(0.5))
                                    .clipShape(Circle())
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: headerHeight)
                        }
                        .buttonStyle(PlainButtonStyle())

                        // Avatar circle (overlapping bottom-left)
                        PhotosPicker(selection: $selectedAvatarItem,
                                   matching: .images,
                                   photoLibrary: .shared()) {
                            ZStack(alignment: .bottomTrailing) {
                                Group {
                                    if let image = localAvatarImage {
                                        Image(uiImage: image)
                                            .resizable()
                                            .aspectRatio(contentMode: .fill)
                                    } else if let avatarUrl = viewModel.userProfile?.avatarUrl,
                                              let url = URL(string: avatarUrl) {
                                        AsyncImage(url: url) { image in
                                            image
                                                .resizable()
                                                .aspectRatio(contentMode: .fill)
                                        } placeholder: {
                                            avatarPlaceholder
                                        }
                                    } else {
                                        avatarPlaceholder
                                    }
                                }
                                .frame(width: 80, height: 80)
                                .clipShape(Circle())
                                .overlay(
                                    Circle()
                                        .stroke(MinimalDesign.Colors.background, lineWidth: 3)
                                )

                                // Small camera badge
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(.white)
                                    .padding(6)
                                    .background(Color.black.opacity(0.6))
                                    .clipShape(Circle())
                                    .offset(x: 2, y: 2)
                            }
                        }
                        .buttonStyle(PlainButtonStyle())
                        .offset(x: 20, y: 40)
                    }

                    // Spacer for avatar overflow
                    Spacer()
                        .frame(height: 52)

                    // MARK: - Form Fields
                    VStack(spacing: 20) {
                        // Display Name Field
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Name")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(.white.opacity(0.6))
                                Spacer()
                                Text("\(displayName.count)/\(maxDisplayNameLength)")
                                    .font(.system(size: 12))
                                    .foregroundColor(displayName.count > maxDisplayNameLength ? .red : .white.opacity(0.4))
                            }

                            TextField("Enter display name", text: $displayName)
                                .onChange(of: displayName) { _, newValue in
                                    if newValue.count > maxDisplayNameLength {
                                        displayName = String(newValue.prefix(maxDisplayNameLength))
                                    }
                                }
                                .font(.system(size: 16))
                                .foregroundColor(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(Color.clear)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(Color.white.opacity(0.3), lineWidth: 1)
                                )
                        }

                        // Bio Field
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Bio")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(.white.opacity(0.6))
                                Spacer()
                                Text("\(bio.count)/\(maxBioLength)")
                                    .font(.system(size: 12))
                                    .foregroundColor(bio.count > maxBioLength ? .red : .white.opacity(0.4))
                            }

                            TextEditor(text: $bio)
                                .onChange(of: bio) { _, newValue in
                                    if newValue.count > maxBioLength {
                                        bio = String(newValue.prefix(maxBioLength))
                                    }
                                }
                                .font(.system(size: 16))
                                .foregroundColor(.white)
                                .frame(height: 100)
                                .scrollContentBackground(.hidden)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(Color.clear)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(Color.white.opacity(0.3), lineWidth: 1)
                                )
                        }
                    }
                    .padding(.horizontal, 20)

                    Spacer(minLength: 50)
                }
            }
            .background(MinimalDesign.Colors.background)
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .foregroundColor(.white.opacity(0.7))
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        Task {
                            await saveProfile()
                        }
                    }
                    .foregroundColor(.white)
                    .disabled(isLoading || displayName.isEmpty)
                }
            }
            .onAppear {
                loadCurrentProfile()
            }
            .onChange(of: selectedAvatarItem) { _, newItem in
                guard let item = newItem else { return }
                Task { @MainActor in
                    do {
                        if let data = try await item.loadTransferable(type: Data.self),
                           let ui = UIImage(data: data) {
                            avatarToCrop = ui
                            showingAvatarCrop = true
                        }
                    } catch {
                        errorMessage = "Failed to load selected image"
                        showError = true
                    }
                }
            }
            .onChange(of: selectedHeaderItem) { _, newItem in
                guard let item = newItem else { return }
                Task { @MainActor in
                    do {
                        if let data = try await item.loadTransferable(type: Data.self) {
                            if let ui = UIImage(data: data) {
                                localHeaderImage = ui
                            }
                            await viewModel.updateHeaderImage(imageData: data)
                        }
                    } catch {
                        errorMessage = "Failed to load selected image"
                        showError = true
                    }
                }
            }
            .alert("Error", isPresented: $showError) {
                Button("OK") {}
            } message: {
                Text(errorMessage)
            }
            .overlay {
                if isLoading {
                    Color.black.opacity(0.5)
                        .ignoresSafeArea()
                        .overlay {
                            ProgressView()
                                .progressViewStyle(CircularProgressViewStyle(tint: .white))
                                .scaleEffect(1.5)
                        }
                }
            }
        }
        .overlay {
            if showingAvatarCrop, let image = avatarToCrop {
                AvatarCropView(
                    image: image,
                    onCropped: { croppedImage in
                        localAvatarImage = croppedImage
                        showingAvatarCrop = false
                        selectedAvatarItem = nil
                        if let data = croppedImage.jpegData(compressionQuality: 0.8) {
                            Task {
                                await viewModel.updateAvatar(imageData: data)
                            }
                        }
                    },
                    onCancel: {
                        showingAvatarCrop = false
                        selectedAvatarItem = nil
                    }
                )
                .transition(.opacity)
                .ignoresSafeArea()
            }
        }
        .animation(.easeInOut(duration: 0.25), value: showingAvatarCrop)
    }

    // MARK: - Header Placeholder

    private var headerPlaceholder: some View {
        Rectangle()
            .fill(Color.white.opacity(0.1))
            .frame(height: headerHeight)
    }

    // MARK: - Avatar Placeholder

    private var avatarPlaceholder: some View {
        Circle()
            .fill(MinimalDesign.Colors.secondary)
            .overlay(
                Image(systemName: "person.fill")
                    .foregroundColor(MinimalDesign.Colors.tertiary)
                    .font(.system(size: 30))
            )
    }

    // MARK: - Profile Loading

    private func loadCurrentProfile() {
        Task {
            await viewModel.loadUserData()

            if let profile = viewModel.userProfile {
                displayName = profile.displayName ?? ""
                bio = profile.bio ?? ""
            }
        }
    }

    // MARK: - Profile Saving

    private func saveProfile() async {
        guard validateInputs() else { return }

        isLoading = true
        defer { isLoading = false }

        await viewModel.updateProfile(
            displayName: displayName,
            bio: bio
        )

        if let error = viewModel.errorMessage, !error.isEmpty {
            errorMessage = error
            showError = true
        } else {
            dismiss()
        }
    }

    // MARK: - Input Validation

    private func validateInputs() -> Bool {
        if displayName.isEmpty {
            errorMessage = "Please enter a display name"
            showError = true
            return false
        }

        if displayName.count < 2 {
            errorMessage = "Display name must be at least 2 characters"
            showError = true
            return false
        }

        return true
    }
}

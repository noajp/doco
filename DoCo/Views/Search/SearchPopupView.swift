//======================================================================
// MARK: - SearchPopupView.swift
// Function: User Search Popup View
// Overview: Glass effect search popup with user search functionality
// Processing: Delegate search to SearchViewModel (MVVM compliant)
//======================================================================

import SwiftUI

struct SearchPopupView: View {
    @Binding var isPresented: Bool
    @Binding var selectedUserIdForProfile: String?
    @StateObject private var viewModel = SearchViewModel()
    @State private var dragOffset: CGFloat = 0
    @State private var isExpanded = false
    @FocusState private var isSearchFieldFocused: Bool

    var body: some View {
        GeometryReader { geometry in
            let safeAreaTop = geometry.safeAreaInsets.top
            let safeAreaBottom = geometry.safeAreaInsets.bottom

            VStack(spacing: 0) {
                // Rectangular popup card with glass effect
                GlassEffectContainer {
                    VStack(spacing: 0) {
                        // Drag handle
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.white.opacity(0.3))
                            .frame(width: 40, height: 5)
                            .padding(.top, 12)
                            .padding(.bottom, 8)
                            .onTapGesture {
                                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                    isExpanded.toggle()
                                    if isExpanded {
                                        isSearchFieldFocused = false
                                    }
                                }
                            }

                        // Search header
                        VStack(spacing: 12) {
                            // Search field with white border
                            HStack(spacing: 12) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundColor(.white.opacity(0.6))

                                TextField("Search users...", text: $viewModel.searchQuery)
                                    .font(.system(size: 15))
                                    .foregroundColor(.white)
                                    .tint(.white)
                                    .textFieldStyle(.plain)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .focused($isSearchFieldFocused)
                                    .onChange(of: viewModel.searchQuery) { _, newValue in
                                        viewModel.performSearch(query: newValue)
                                    }
                                    .colorScheme(.dark)

                                if !viewModel.searchQuery.isEmpty {
                                    Button(action: {
                                        viewModel.searchQuery = ""
                                    }) {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 16))
                                            .foregroundColor(.white.opacity(0.4))
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(Color.clear)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color.white.opacity(0.3), lineWidth: 1)
                            )

                            // Close button
                            Button(action: {
                                withAnimation(.easeInOut(duration: 0.3)) {
                                    isPresented = false
                                }
                            }) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.6))
                                    .frame(width: 32, height: 32)
                                    .background(Color.clear)
                                    .overlay(
                                        Circle()
                                            .stroke(Color.white.opacity(0.3), lineWidth: 1)
                                    )
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)

                        Divider()
                            .background(Color.white.opacity(0.2))

                        // Search results
                        if viewModel.isSearching {
                            VStack {
                                Spacer()
                                ProgressView()
                                    .tint(.white)
                                Text("Searching...")
                                    .font(.caption)
                                    .foregroundColor(.white.opacity(0.7))
                                    .padding(.top, 8)
                                Spacer()
                            }
                            .frame(maxWidth: .infinity)
                        } else if viewModel.searchQuery.isEmpty {
                            VStack(spacing: 12) {
                                Spacer()
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 48))
                                    .foregroundColor(.white.opacity(0.3))

                                Text("Search for users")
                                    .font(.title3)
                                    .fontWeight(.medium)
                                    .foregroundColor(.white)

                                Text("Find people to follow and connect with")
                                    .font(.body)
                                    .foregroundColor(.white.opacity(0.7))
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 32)
                                Spacer()
                            }
                        } else if viewModel.searchResults.isEmpty {
                            VStack(spacing: 12) {
                                Spacer()
                                Image(systemName: "person.slash")
                                    .font(.system(size: 48))
                                    .foregroundColor(.white.opacity(0.3))

                                Text("No users found")
                                    .font(.title3)
                                    .fontWeight(.medium)
                                    .foregroundColor(.white)

                                Text("Try searching with a different name")
                                    .font(.body)
                                    .foregroundColor(.white.opacity(0.7))
                                Spacer()
                            }
                        } else {
                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(viewModel.searchResults) { user in
                                        SearchResultRow(user: user)
                                            .contentShape(Rectangle())
                                            .onTapGesture {
                                                selectedUserIdForProfile = user.id
                                                isPresented = false
                                            }

                                        if user.id != viewModel.searchResults.last?.id {
                                            Divider()
                                                .background(Color.white.opacity(0.1))
                                                .padding(.leading, 70)
                                        }
                                    }
                                }
                                .padding(.top, 8)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: isExpanded ? geometry.size.height : min(geometry.size.height * 0.75, 550))
                .coordinatedGlassEffect(id: "search-popup", cornerRadius: 0)
                .overlay(
                    Rectangle()
                        .stroke(Color.white.opacity(0.3), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.4), radius: 20, x: 0, y: -5)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .offset(y: dragOffset)
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: isExpanded)
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            if isExpanded {
                                // When expanded, only allow downward drag
                                if value.translation.height > 0 {
                                    dragOffset = value.translation.height
                                }
                            } else {
                                // When not expanded, allow upward and downward drag
                                if value.translation.height < 0 {
                                    // Upward drag - expand gesture
                                    dragOffset = value.translation.height
                                } else if value.translation.height > 0 {
                                    // Downward drag - close gesture
                                    dragOffset = value.translation.height
                                }
                            }
                        }
                        .onEnded { value in
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                if value.translation.height < -80 && !isExpanded {
                                    // Swipe up to expand to full screen
                                    isExpanded = true
                                    dragOffset = 0
                                    isSearchFieldFocused = false
                                } else if value.translation.height > 80 {
                                    // Swipe down
                                    if isExpanded {
                                        // Collapse from full screen to default
                                        isExpanded = false
                                        dragOffset = 0
                                    } else {
                                        // Close completely
                                        isPresented = false
                                    }
                                } else {
                                    // Return to current state position
                                    dragOffset = 0
                                }
                            }
                        }
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(true)
        .onAppear {
            // Auto focus on search field
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                isSearchFieldFocused = true
            }
        }
        .onChange(of: isSearchFieldFocused) { _, isFocused in
            if isFocused && !isExpanded {
                // Expand when keyboard appears
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    isExpanded = true
                }
            }
        }
    }

}

// MARK: - Search Result Row
struct SearchResultRow: View {
    let user: UserProfile

    var body: some View {
        HStack(spacing: 12) {
            // Avatar
            Circle()
                .fill(Color.white.opacity(0.15))
                .frame(width: 50, height: 50)
                .overlay(
                    Text(user.displayName?.prefix(1).uppercased() ?? "U")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.white)
                )

            // User info
            VStack(alignment: .leading, spacing: 4) {
                Text(user.displayName ?? "Unknown User")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)

                if let userid = user.userid {
                    Text("@\(userid)")
                        .font(.system(size: 14))
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Chevron icon
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.white.opacity(0.4))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

#Preview {
    ZStack {
        // Map background
        Color.blue.opacity(0.3)
            .ignoresSafeArea()

        SearchPopupView(
            isPresented: .constant(true),
            selectedUserIdForProfile: .constant(nil)
        )
    }
    .glassContainer()
}

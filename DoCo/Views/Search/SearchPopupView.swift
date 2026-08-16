//======================================================================
// MARK: - SearchPopupView.swift
// Function: User Search Popup View
// Overview: Apple Maps style bottom sheet with user search functionality
// Processing: Delegate search to SearchViewModel (MVVM compliant)
//======================================================================

import SwiftUI

struct SearchPopupView: View {
    @Binding var isPresented: Bool
    @Binding var selectedUserIdForProfile: String?
    @StateObject private var viewModel = SearchViewModel()
    @FocusState private var isSearchFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // 自前のグラバー: システムのドラッグインジケータはデテントによって
            // 余白が変わるため、非表示にしてここで固定位置に描く
            Capsule()
                .fill(Color.white.opacity(0.3))
                .frame(width: 36, height: 5)
                .padding(.top, 10)

            // Search field
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField("Search users...", text: $viewModel.searchQuery)
                    .font(.system(size: 17))
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($isSearchFieldFocused)
                    .onChange(of: viewModel.searchQuery) { _, newValue in
                        viewModel.performSearch(query: newValue)
                    }

                if !viewModel.searchQuery.isEmpty {
                    Button {
                        viewModel.searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .modifier(SearchBarGlassModifier())
            .padding(.horizontal, 16)
            // グラバーとの間隔(グラバー10+5+ここ18=上辺から常に一定)
            .padding(.top, 18)
            .padding(.bottom, 16)

            // Content
            if viewModel.isSearching {
                VStack(spacing: 8) {
                    Spacer()
                    ProgressView()
                    Text("Searching...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else if !viewModel.searchQuery.isEmpty && viewModel.searchResults.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Text("No users found")
                        .font(.headline)
                        .foregroundColor(.white)
                    Text("Try searching with a different name")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else if !viewModel.searchResults.isEmpty {
                Divider()
                    .background(Color.white.opacity(0.15))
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
            } else {
                // Empty state - subtle hint text only
                VStack(spacing: 8) {
                    Spacer()
                    Text("Find people to follow")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
        .onAppear {
            // 自動フォーカスしない（キーボードでシートが全画面展開されるのを防ぐ）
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

// MARK: - Search Bar Glass Modifier
struct SearchBarGlassModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular, in: .capsule)
        } else {
            content
                .background(.ultraThinMaterial)
                .clipShape(Capsule())
        }
    }
}

#Preview {
    ZStack {
        Color.blue.opacity(0.3)
            .ignoresSafeArea()
    }
    .sheet(isPresented: .constant(true)) {
        SearchPopupView(
            isPresented: .constant(true),
            selectedUserIdForProfile: .constant(nil)
        )
        .presentationDetents([.height(88), .medium, .large])
        .presentationDragIndicator(.hidden)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationBackground(MinimalDesign.Colors.background)
        .presentationCornerRadius(20)
        .colorScheme(.dark)
    }
}

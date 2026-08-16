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

    // 検索シートは真っ黒ではなく少しグレー寄りにして、マップの上で
    // 「浮いているパネル」として見えるようにする
    static let sheetBackground = Color(white: 0.11)
    static let fieldBackground = Color(white: 0.17)
    static let mutedText = Color.white.opacity(0.55)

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
                    .foregroundColor(Self.mutedText)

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
                            .foregroundColor(Self.mutedText.opacity(0.7))
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Self.fieldBackground, in: Capsule())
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
                        .foregroundColor(Self.mutedText)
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
                        .foregroundColor(Self.mutedText)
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
                // 検索前: おすすめユーザーを丸アイコンで並べる
                suggestionsGrid
            }
        }
        .task {
            await viewModel.loadSuggestions()
        }
        .onAppear {
            // 自動フォーカスしない（キーボードでシートが全画面展開されるのを防ぐ）
        }
    }
}

// MARK: - Suggestions Grid
extension SearchPopupView {

    /// 検索していないときの初期表示。丸アイコンのグリッドで人を探せる
    fileprivate var suggestionsGrid: some View {
        ScrollView {
            if viewModel.suggestedUsers.isEmpty {
                Text("Find people to follow")
                    .font(.subheadline)
                    .foregroundColor(Self.mutedText)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Suggested")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Self.mutedText)
                        .padding(.horizontal, 16)

                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4),
                        spacing: 18
                    ) {
                        ForEach(viewModel.suggestedUsers) { user in
                            Button {
                                selectedUserIdForProfile = user.id
                                isPresented = false
                            } label: {
                                SuggestedUserBubble(user: user)
                            }
                            .buttonStyle(PlainButtonStyle())
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
        }
    }
}

// MARK: - Suggested User Bubble
struct SuggestedUserBubble: View {
    let user: UserProfile

    var body: some View {
        VStack(spacing: 6) {
            avatar
                .frame(width: 62, height: 62)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.12), lineWidth: 0.5))

            Text(user.displayName ?? user.userid ?? "User")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.white.opacity(0.85))
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    @ViewBuilder
    private var avatar: some View {
        if let urlString = user.avatarUrl, let url = URL(string: urlString) {
            AsyncImage(url: url) { phase in
                if case .success(let image) = phase {
                    image.resizable().aspectRatio(contentMode: .fill)
                } else {
                    initialPlaceholder
                }
            }
        } else {
            initialPlaceholder
        }
    }

    private var initialPlaceholder: some View {
        Circle()
            .fill(MinimalDesign.Colors.secondaryBackground)
            .overlay(
                Text((user.displayName ?? user.userid ?? "U").prefix(1).uppercased())
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundColor(.white.opacity(0.8))
            )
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

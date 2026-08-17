//======================================================================
// MARK: - Comment.swift
// Purpose: Comment data model for post comments functionality
// Path: DoCo/Models/Comment.swift
//======================================================================

import Foundation

struct Comment: Identifiable, Equatable {
    let id: UUID
    let postId: UUID
    let createdAt: Date
    let text: String
    let authorName: String
    let authorId: String
    /// 投稿者のアバターURL。未設定ならイニシャル表示にフォールバックする
    let authorAvatarUrl: String?

    init(
        id: UUID = UUID(),
        postId: UUID,
        text: String,
        authorName: String,
        authorId: String,
        authorAvatarUrl: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.postId = postId
        self.createdAt = createdAt
        self.text = text
        self.authorName = authorName
        self.authorId = authorId
        self.authorAvatarUrl = authorAvatarUrl
    }
}

import BiliKit
import SwiftUI

struct CommentListView: View {
    @ObservedObject var model: DetailModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("评论")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Spacer()
                Button {
                    Task { await model.toggleCommentSort() }
                } label: {
                    Text(model.commentsByHot ? "按热度" : "按时间")
                        .font(Theme.caption(11))
                        .foregroundStyle(Theme.accentBlue)
                }
                .buttonStyle(.plain)
            }

            if let error = model.commentError {
                Text(error).foregroundStyle(.secondary)
                Button("重试") { Task { await model.loadComments(refresh: model.comments.isEmpty) } }
            }
            if model.loadingComments { ProgressView().controlSize(.small) }
            if model.comments.isEmpty && !model.loadingComments && model.commentError == nil {
                Text("暂无评论")
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.vertical, 16)
            } else {
                ForEach(model.comments) { comment in
                    CommentRow(comment: comment)
                    if comment.id != model.comments.last?.id {
                        Divider().overlay(Theme.border)
                    }
                }

                if model.hasMoreComments && !model.loadingComments && model.commentError == nil {
                    Button {
                        Task { await model.loadComments(refresh: false) }
                    } label: {
                        Text("加载更多评论")
                            .font(Theme.body(12))
                            .foregroundStyle(Theme.accentBlue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: Theme.radiusMedium))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

struct CommentRow: View {
    let comment: Comment

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            AsyncImage(url: comment.user.avatarURL) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Circle().fill(Theme.controlBackground)
            }
            .frame(width: 34, height: 34)
            .clipShape(Circle())

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text(comment.user.name)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.accentBlue)
                    if let location = comment.location, !location.isEmpty {
                        Text(location)
                            .font(Theme.caption(10))
                            .foregroundStyle(Theme.textTertiary)
                    }
                    Spacer()
                    Text(comment.publishTimeText)
                        .font(Theme.caption(10))
                        .foregroundStyle(Theme.textTertiary)
                }

                Text(comment.content)
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 16) {
                    Label(likeText(comment.likeCount), systemImage: "hand.thumbsup")
                    if comment.replyCount > 0 {
                        Label("\(comment.replyCount)", systemImage: "bubble.right")
                    }
                }
                .font(Theme.caption(10))
                .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(.vertical, 8)
    }

    private func likeText(_ count: Int) -> String {
        if count >= 10_000 {
            return String(format: "%.1f万", Double(count) / 10_000)
        }
        return "\(count)"
    }
}

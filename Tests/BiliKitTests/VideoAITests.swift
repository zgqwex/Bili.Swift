import XCTest
@testable import BiliKit

final class VideoAITests: XCTestCase {
    func testStationConclusionKeepsOnlyUsableChapters() throws {
        let data = Data(#"""
        {"code":0,"model_result":{"summary":"  分集总结  ","outline":[
          {"timestamp":0,"title":"引言"},{"timestamp":-1,"title":"错误"},{"timestamp":16,"title":"正文"}]}}
        """#.utf8)
        let result = try JSONDecoder().decode(VideoConclusion.self, from: data)
        XCTAssertEqual(result.summary, "分集总结")
        XCTAssertEqual(result.chapters.map(\.timestamp), [0, 16])
        for empty in [#"{"code":-1}"#, #"{"code":0,"model_result":{"summary":" "}}"#] {
            XCTAssertThrowsError(try JSONDecoder().decode(VideoConclusion.self, from: Data(empty.utf8)))
        }
    }

    func testSubtitleSourceAndText() throws {
        let data = Data(#"""
        {"subtitle":{"subtitles":[
          {"lan":"zh-CN","subtitle_url":"https://hdslb.com.example.invalid/private"},
          {"lan":"en","subtitle_url":"//aisubtitle.hdslb.com/en"},
          {"lan":"ai-zh","subtitle_url":"//aisubtitle.hdslb.com/auto"},
          {"lan":"zh-CN","subtitle_url":"//i0.hdslb.com/zh?a=1%2B2"}]}}
        """#.utf8)
        let index = try JSONDecoder().decode(SubtitleIndex.self, from: data)
        XCTAssertEqual(index.preferred?.absoluteString, "https://i0.hdslb.com/zh?a=1%2B2")
        let doc = Data(#"{"body":[{"content":" 甲 "},{"content":null},{"content":"\n"},{"content":"乙"}]}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(SubtitleDocument.self, from: doc).text, "甲\n乙")
    }

    func testLongSubtitlesCoverTheWholeTimeline() {
        let full = "开头" + String(repeating: "字幕", count: 30000) + "结尾"
        let sample = VideoAIInput.excerpts(full, limit: 1000)
        XCTAssertTrue(sample.hasPrefix("开头"))
        XCTAssertTrue(sample.hasSuffix("结尾"))
        XCTAssertLessThan(sample.count, 1050)
        XCTAssertEqual(VideoAIInput.excerpts("短视频", limit: 1000), "短视频")
    }

    func testChatRequestIsSeparateFromBilibiliAndPreservesEndpointPath() throws {
        for url in ["https://example.org/v1/", "https://example.org/v1/chat/completions"] {
            let chat = try AIChat(address: url, key: "fake")
            let request = try chat.chatRequest(model: "demo", instructions: "任务", input: "资料", stream: true)
            XCTAssertEqual(request.url?.absoluteString, "https://example.org/v1/chat/completions")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fake")
            XCTAssertFalse(request.httpShouldHandleCookies)
            XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
            XCTAssertNil(request.value(forHTTPHeaderField: "Referer"))
            let body = try XCTUnwrap(try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
            XCTAssertEqual(body["stream"] as? Bool, true)
            XCTAssertEqual(body["model"] as? String, "demo")
            let messages = try XCTUnwrap(body["messages"] as? [[String:String]])
            XCTAssertEqual(messages.map { $0["role"] }, ["system", "user"])
            XCTAssertEqual(messages.map { $0["content"] }, ["任务", "资料"])
        }
        let local = try AIChat(address: "http://127.0.0.1:11434/v1", key: "")
        XCTAssertNil(try local.chatRequest(model: "demo", instructions: "", input: "", stream: false)
            .value(forHTTPHeaderField: "Authorization"))
        XCTAssertThrowsError(try local.chatRequest(model: " ", instructions: "", input: "", stream: false))
        for invalid in ["http://example.com/v1", "file:///tmp/a", "https://name:key@example.com",
                        "https://example.com?token=test", "http://localhost.example.com/v1"] {
            XCTAssertThrowsError(try AIChat(address: invalid, key: "test"))
        }
    }

    func testMiMoDoesNotRouteKeysToTheOtherPlan() throws {
        let regular = "https://api.xiaomimimo.com/v1"
        let plan = "https://token-plan-cn.xiaomimimo.com/v1"
        for key in ["tp-example", "ttp-example"] {
            XCTAssertThrowsError(try AIChat(address: regular, key: key))
            XCTAssertNoThrow(try AIChat(address: plan, key: key))
        }
        XCTAssertThrowsError(try AIChat(address: plan, key: "sk-example"))
        let request = try AIChat(address: regular, key: "sk-example")
            .chatRequest(model: "mimo-v2.6-flash", instructions: "", input: "test", stream: true)
        XCTAssertEqual(request.url?.absoluteString, regular + "/chat/completions")
    }

    func testFullStreamAndErrorResponses() throws {
        XCTAssertEqual(try AIChat.content(Data(#"{"choices":[{"message":{"content":"完整回答"}}]}"#.utf8)), "完整回答")
        XCTAssertEqual(try AIChat.content(Data(#"{"choices":[{"delta":{"content":" 你好"}}]}"#.utf8)), " 你好")
        XCTAssertEqual(try AIChat.content(Data(#"{"choices":[{"delta":{"reasoning_content":"不可见"}}]}"#.utf8)), "")
        XCTAssertEqual(try AIChat.content(Data(#"{"choices":[]}"#.utf8)), "")
        XCTAssertThrowsError(try AIChat.content(Data(#"{"error":{"message":"denied"}}"#.utf8)))
    }
}

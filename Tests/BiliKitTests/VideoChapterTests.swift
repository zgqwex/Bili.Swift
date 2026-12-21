import XCTest
@testable import BiliKit

final class VideoChapterTests: XCTestCase {
    func testPlayerIndexKeepsValidMarkersAndSubtitleURL() throws {
        let json = #"""
        {"view_points":[
            {"from":"37","to":135,"content":"  第二章  "},{"from":0,"content":"第一章"},
            {"from":37,"content":"重复"},{"from":39,"content":" "},{"from":-2,"content":"无效"},
            null,42,{"content":"缺少时间"},{"from":150,"content":"越界"}],
         "subtitle":{"subtitles":[{"lan":"zh-CN","subtitle_url":"//i0.hdslb.com/a"}]}}
        """#
        let index = try JSONDecoder().decode(PlayerMetadata.self, from: Data(json.utf8))
        XCTAssertEqual(index.subtitleURL?.absoluteString, "https://i0.hdslb.com/a")
        XCTAssertEqual(index.chapters.map(\.timestamp), [0, 37, 150])
        let valid = VideoChapter.normalized(index.chapters, duration: 150)
        XCTAssertEqual(valid.map(\.title), ["第一章", "第二章"])
        XCTAssertEqual(VideoChapter.current(in: valid, seconds: 36.99)?.id, 0)
        XCTAssertEqual(VideoChapter.current(in: valid, seconds: 37)?.id, 37)
        XCTAssertNil(VideoChapter.current(in: valid, seconds: .nan))
    }

    func testChaptersAndSubtitlesDecodeIndependently() throws {
        let missing = try JSONDecoder().decode(PlayerMetadata.self, from: Data(#"{"view_points":null}"#.utf8))
        XCTAssertTrue(missing.chapters.isEmpty)
        let json = #"{"subtitle":"bad","view_points":[{"from":5,"content":"测试"}]}"#
        let info = try JSONDecoder().decode(PlayerMetadata.self, from: Data(json.utf8))
        XCTAssertEqual(info.chapters.first?.title, "测试")
        XCTAssertNil(VideoChapter.current(in: info.chapters, seconds: 1))
        XCTAssertNil(info.subtitleURL)
    }

    func testDescriptionTimecodesRespectDurationAndLineBoundaries() {
        let text = """
        片长 12:30 与一般文本
        00:00 开头
        1:90 无效
        1:20:99 无效秒
        - [01:20] 步骤一
        【1：02：03】步骤二
        01:02:04 超出范围
        00:00 重复
        """
        let chapters = VideoChapter.timecodes(in: text, duration: 3724)
        XCTAssertEqual(chapters.map(\.timestamp), [0, 80, 3723])
        XCTAssertEqual(chapters.map(\.title), ["开头", "步骤一", "步骤二"])
    }

    func testModelMarkersMustMatchProvidedSubtitleTimes() throws {
        let json = #"{"body":[{"from":0.9,"content":"开始"},{"from":1.0,"content":"继续"},{"from":"17.6","content":"下段"}]}"#
        let doc = try JSONDecoder().decode(SubtitleDocument.self, from: Data(json.utf8))
        XCTAssertEqual(doc.text, "开始\n继续\n下段")
        let timed = doc.transcript(timed: true)
        XCTAssertEqual(timed, "[0:00] 开始\n继续\n[0:17] 下段")
        let page = VideoPage(id: 2, index: 1, title: "分集", durationSeconds: 100)
        let detail = VideoDetail(bvid: "video", aid: 1, title: "测试", description: "0:20 其他时间",
                                 coverURL: nil, authorName: "作者", authorAvatarURL: nil, authorMid: 1,
                                 playCountText: "", danmakuCountText: "", likeCountText: "", coinCountText: "",
                                 favoriteCountText: "", publishTimeText: "", durationSeconds: 100, pages: [page])
        let response = "[00:00] 介绍\n[00:17] 下段\n[00:20] 未提供\n[13:00] 越界"
        for subtitles in [timed, nil] {
            let input = VideoAIInput(detail: detail, part: page, subtitles: subtitles, comments: nil, onDevice: false)
            XCTAssertEqual(input.chapters(from: response, duration: 100).map(\.id), subtitles == nil ? [] : [0, 17])
        }
    }
}

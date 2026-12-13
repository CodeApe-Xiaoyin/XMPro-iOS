import XCTest
@testable import XMProCore

final class CatalogMatchBenchmarkTests: XCTestCase {
    func testBenchmarkMatchingAcross30RealXimalayaAudiobooks() async throws {
        guard ProcessInfo.processInfo.environment["XMPRO_BENCHMARK"] == "1" else {
            throw XCTSkip("Set XMPRO_BENCHMARK=1 to run the 30-book live matching benchmark")
        }

        let queries = [
            "大奉打更人",
            "凡人修仙传",
            "诡秘之主",
            "道诡异仙",
            "神秘复苏",
            "遮天",
            "斗破苍穹",
            "剑来",
            "雪中悍刀行",
            "盗墓笔记",
            "鬼吹灯",
            "庆余年",
            "三体",
            "明朝那些事儿",
            "白眉大侠",
            "三国演义",
            "诛仙",
            "完美世界",
            "斗罗大陆",
            "牧神记",
            "青山",
            "蛊真人",
            "鸣龙",
            "解春衫",
            "十日终焉",
            "我不是戏神",
            "宿命之环",
            "仙逆",
            "超级惊悚直播",
            "灵境行者",
        ]

        let xmly = XmlyClient()
        let tingyou = TingyouClient()

        var totalTracksTested = 0
        var matchedCount = 0
        var failedNotOnTingyou = 0
        var failedFalseNegative = 0
        var suspectMismatchCount = 0

        var lines: [String] = []
        lines.append("=== 30-BOOK LIVE MATCHING BENCHMARK (V2) ===")

        for query in queries {
            do {
                let searchPage = try await xmly.search(query: query, kind: "album", page: 1, pageSize: 3)
                guard let album = searchPage.albums.first else {
                    lines.append("[SKIP] \(query): Ximalaya search returned 0 albums")
                    continue
                }
                let page1 = try await xmly.album(albumId: album.id, page: 1, pageSize: 20)
                let midPageNum = page1.total > 120 ? 3 : 1
                let pageMid = (midPageNum > 1)
                    ? (try? await xmly.album(albumId: album.id, page: midPageNum, pageSize: 20))
                    : nil

                var sampleTracks: [Track] = []
                if let t1 = page1.tracks.dropFirst(min(1, max(0, page1.tracks.count - 1))).first {
                    sampleTracks.append(t1)
                }
                if let pMid = pageMid, let tMid = pMid.tracks.dropFirst(min(5, max(0, pMid.tracks.count - 1))).first {
                    sampleTracks.append(tMid)
                }

                let coreTitle = TingyouMatcher.extractCoreTitle(page1.album.title)
                lines.append("\n[BOOK] query=\(query) | xmlyId=\(album.id) | title=\(page1.album.title) | artist=\(page1.album.artist) | total=\(page1.total) | core=\(coreTitle)")

                for track in sampleTracks {
                    totalTracksTested += 1
                    do {
                        let detail = try await tingyou.resolveDetailed(track: track, albumTotal: page1.total)
                        matchedCount += 1
                        let durDiff = abs(detail.chapter.duration - track.duration)
                        let flag = (track.duration > 30 && detail.chapter.duration > 30 && durDiff > max(60, track.duration * 0.45)) ? " ⚠️DUR_DIFF" : ""
                        if !flag.isEmpty { suspectMismatchCount += 1 }
                        lines.append("  [OK]   xm#\(track.officialPosition ?? -1) '\(track.title)' -> tyAlbum=\(detail.album.id)('\(detail.album.title)', teller='\(detail.album.teller)', count=\(detail.album.count), aScore=\(detail.albumScore)) -> ch#\(detail.chapter.index) '\(detail.chapter.title)' (cScore=\(detail.chapterScore), dur=\(Int(detail.chapter.duration))s vs xm=\(Int(track.duration))s)\(flag)")
                    } catch {
                        let directHits = (try? await tingyou.search(keyword: query, page: 1)) ?? []
                        let preview = directHits.prefix(3).map { "\($0.id):'\($0.title)'[\($0.teller),\($0.count)集]" }.joined(separator: " ; ")
                        let hasPotentialHit = directHits.contains {
                            TingyouMatcher.normalize($0.title).contains(TingyouMatcher.normalize(query))
                        }
                        if hasPotentialHit {
                            failedFalseNegative += 1
                            lines.append("  [MISS] xm#\(track.officialPosition ?? -1) '\(track.title)' | err=\(error.localizedDescription)")
                            lines.append("         tingyou('\(query)') has \(directHits.count) hits: \(preview)")
                        } else {
                            failedNotOnTingyou += 1
                            lines.append("  [NO-CAT] xm#\(track.officialPosition ?? -1) '\(track.title)' | err=\(error.localizedDescription) | tingyou('\(query)')=\(directHits.count) hits")
                        }
                    }
                }
            } catch {
                lines.append("[ERR] \(query): \(error.localizedDescription)")
            }
        }

        lines.append("\n=== SUMMARY ===")
        lines.append("Tested tracks: \(totalTracksTested)")
        lines.append("Matched: \(matchedCount)")
        lines.append("Suspect duration diff: \(suspectMismatchCount)")
        lines.append("Rejected/Missed with Tingyou keyword hits (inspect whether intentional guardrail or FN): \(failedFalseNegative)")
        lines.append("Not in Tingyou catalog: \(failedNotOnTingyou)")

        let report = lines.joined(separator: "\n")
        print(report)
        let outUrl = URL(fileURLWithPath: "/tmp/tingyou_benchmark_v2_report.txt")
        try? report.write(to: outUrl, atomically: true, encoding: .utf8)
    }
}

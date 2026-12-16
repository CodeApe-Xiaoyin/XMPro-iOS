import Foundation
import XCTest
@testable import XMProCore

final class LiveApiSmokeTests: XCTestCase {
    func testLivePublicEndpoints() async throws {
        let client = XmlyClient()
        let exp = XmlyExperience(client: client)

        // 1. Channels
        let channels = try await exp.channels()
        print("[LIVE] channels count = \(channels.count), first = \(channels.first?.title ?? "none")")
        XCTAssertFalse(channels.isEmpty, "channels should not be empty")

        // 2. Categories
        let categories = try await exp.categories()
        print("[LIVE] category groups count = \(categories.count)")
        XCTAssertFalse(categories.isEmpty, "categories should not be empty")

        // 3. Home modules
        if let firstCh = channels.first {
            let home = try await exp.home(pageId: firstCh.pageId)
            print("[LIVE] home sections = \(home.sections.count), tabs = \(home.tabs.count)")
        }

        // 4. Search albums
        let search = try await client.search(query: "郭德纲", kind: "album", page: 1, pageSize: 5)
        print("[LIVE] search albums = \(search.albums.count), total = \(search.total), first = \(search.albums.first?.title ?? "none")")
        XCTAssertFalse(search.albums.isEmpty, "search albums should not be empty")

        // 5. Album detail & tracks (guards album cover URL + anchor UID)
        let albumId = try XCTUnwrap(search.albums.first?.id)
        let albumPage = try await client.album(albumId: albumId, page: 1, pageSize: 20)
        print("[LIVE] album '\(albumPage.album.title)' cover = \(albumPage.album.coverUrl ?? "nil"), artist = \(albumPage.album.artist) (uid=\(albumPage.album.artistUid ?? "nil")), tracks = \(albumPage.tracks.count) / total = \(albumPage.total)")
        XCTAssertFalse(albumPage.tracks.isEmpty, "album tracks should not be empty")
        let coverUrl = try XCTUnwrap(albumPage.album.coverUrl, "album coverUrl should be populated via fallback")
        XCTAssertTrue(coverUrl.hasPrefix("https://") || coverUrl.hasPrefix("http://"), "album coverUrl should be a valid HTTP(S) URL: \(coverUrl)")
        if let anchorUid = albumPage.album.artistUid {
            let authorAlbums = try await exp.userAlbums(uid: anchorUid, page: 1, pageSize: 10)
            print("[LIVE] author uid=\(anchorUid) albums = \(authorAlbums.albums.count) / total = \(authorAlbums.total)")
            XCTAssertFalse(authorAlbums.albums.isEmpty, "author albums should not be empty")
        }

        // 6. Track comments
        let firstTrack = try XCTUnwrap(albumPage.tracks.first)
        let comments = try await client.trackComments(number: firstTrack.number, page: 1, pageSize: 5)
        print("[LIVE] comments count = \(comments.comments.count), total = \(comments.total)")

        // 7. Skip segment
        let skip = try await client.skipSegment(albumId: albumId)
        print("[LIVE] skipSegment head=\(skip?.effectiveHeadMs ?? -1)ms tail=\(skip?.effectiveTailMs ?? -1)ms")

        // 8. Resolve a free track if present
        if let freeTrack = albumPage.tracks.first(where: { $0.isPaid == false }) ?? albumPage.tracks.first {
            do {
                let resolved = try await client.resolve(number: freeTrack.number, quality: "auto")
                print("[LIVE] resolved url = \(resolved.url.prefix(70))... quality = \(resolved.actualQuality)")
                XCTAssertTrue(resolved.url.hasPrefix("https://") || resolved.url.hasPrefix("http://"))
            } catch let err as XmlyError {
                print("[LIVE] resolve returned expected auth/paid error for anonymous: \(err.code) - \(err.message)")
                XCTAssertTrue(["login_required", "permission_denied", "preview_only"].contains(err.code), "Unexpected resolve error: \(err)")
            }
        }
        // 9. Real-world URL / RSS import verification (Ximalaya album URL + live public RSS feed)
        let rssClient = RssPodcastClient()
        let xmlyImported = try await rssClient.importFromInput(
            "https://www.ximalaya.com/album/\(albumId)",
            xmlyClient: client
        )
        print("[LIVE] URL imported Ximalaya album '\(xmlyImported.title)' episodes=\(xmlyImported.episodes.count)")
        XCTAssertEqual(xmlyImported.kind, .ximalaya)
        XCTAssertEqual(xmlyImported.ximalayaAlbumId, albumId)
        XCTAssertFalse(xmlyImported.episodes.isEmpty)

        // Try well-known public podcast RSS feeds (gracefully handles regional network filters)
        let publicFeeds = [
            "https://feeds.fireside.fm/teahour/rss",
            "https://justpodmedia.com/rss/left-right.xml",
            "https://feeds.simplecast.com/54nAGcIl",
        ]
        var importedRss: CustomPodcastAlbum?
        for feedUrl in publicFeeds {
            if let album = try? await rssClient.importFromInput(feedUrl, xmlyClient: client) {
                importedRss = album
                print("[LIVE] RSS imported '\(album.title)' author='\(album.author)' episodes=\(album.episodes.count) firstStream=\(album.episodes.first?.streamUrl?.prefix(60) ?? "nil")")
                break
            }
        }
        if let rssAlbum = importedRss {
            XCTAssertEqual(rssAlbum.kind, .rss)
            XCTAssertFalse(rssAlbum.episodes.isEmpty)
            XCTAssertNotNil(rssAlbum.episodes.first?.streamUrl)
        } else {
            print("[LIVE] Public external RSS feeds unreachable from current network; offline parser unit tests cover RSS 2.0/Atom.")
        }
    }
}

import QtQuick
import QtTest
import "../../modules/ii/sidebarLeft/news_stories.js" as Stories

TestCase {
    name: "SidebarNewsStories"

    readonly property var articles: [
        { feed: "https://example.org/uk", source: "News", title: "One" },
        { feed: "https://example.org/tech", source: "News", title: "Two" },
        { feed: "https://example.org/uk", source: "News", title: "Three" },
        { feed: "https://example.org/tech", source: "News", title: "Four" },
    ]

    function test_previewPreservesInterleavedOrder() {
        compare(Stories.select(articles, false, "").map(item => item.title), ["One", "Two", "Three"])
        compare(Stories.select(articles, true, ""), articles)
    }

    function test_filterSeparatesTopicsFromSamePublisher() {
        compare(Stories.channels(articles).length, 2)
        const selected = Stories.select(articles, true, articles[1].feed)
        compare(selected.map(item => item.title), ["Two", "Four"])
    }

    function test_refreshDropsUnavailableFilter() {
        const refreshed = [articles[0], articles[2]]
        compare(Stories.select(refreshed, true, articles[1].feed), refreshed)
    }

    function test_onlyNormalizedLocalImagesReachQt() {
        const filename = "a".repeat(64) + ".jpg"
        const preview = "file:///tmp/cache/sidebar-news/previews/" + filename
        compare(Stories.previewPath(preview), preview)
        compare(Stories.previewPath("https://example.org/sidebar-news/previews/" + filename), "")
        compare(Stories.previewPath("file:///tmp/" + filename), "")
        compare(Stories.previewPath("file:///tmp/cache/sidebar-news/previews/something.jpg"), "")
        compare(Stories.previewPath(undefined), "")
    }
}

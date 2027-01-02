import XCTest
@testable import KonturCore

final class GuideTests: XCTestCase {
    func testEveryGuideCanFinishAndRewindWithoutSkippedPages() {
        XCTAssertEqual(GuideTopic.allCases.count, 6)
        for topic in GuideTopic.allCases {
            var c = GuideCursor(topic: topic)
            XCTAssertTrue(c.atStart)
            c.back()
            XCTAssertTrue(c.atStart)
            for (index, step) in topic.pages.enumerated() {
                XCTAssertEqual(index, c.position)
                XCTAssertEqual(c.atEnd, index == topic.pages.count - 1)
                XCTAssertFalse(step.heading.isEmpty)
                XCTAssertFalse(step.explanation.isEmpty)
                XCTAssertEqual(Set(step.links).count, step.links.count)
                for child in step.related {
                    var fork = c
                    fork.choose(child, related: true)
                    XCTAssertEqual(fork.position, 0)
                    XCTAssertEqual(fork.parents, [topic])
                    fork.back()
                    XCTAssertEqual(fork, c)
                    fork.choose(child, related: true)
                    for _ in child.pages { fork.next() }
                    XCTAssertTrue(fork.atEnd)
                    fork.returnToParent()
                    XCTAssertEqual(fork, c)
                }
                c.next()
            }
            XCTAssertTrue(c.atEnd)
            for _ in topic.pages { c.back() }
            XCTAssertEqual(c, GuideCursor(topic: topic))
        }
    }

    func testProjectShortcutsDoNotForwardUntrustedValues() {
        let ref = "abcdefghijklmnopqrst"
        let base = "https://supabase.com/dashboard/project/" + ref
        for input in [ref, "https://" + ref + ".supabase.co/", base, base + "/settings/api-keys"] {
            XCTAssertEqual(ProjectShortcut.reference(input), ref)
            for path in ProjectShortcut.Destination.allCases {
                XCTAssertEqual(ProjectShortcut.link(input, path)?.absoluteString, base + "/" + path.rawValue)
            }
            XCTAssertEqual(ProjectShortcut.keys(input)?.absoluteString, base + "/settings/api-keys")
        }
        for input in ["", "http://" + ref + ".supabase.co", "https://" + ref + ".supabase.co.example.org",
                      "https://own.example.com", "https://user" + "@supabase.com/dashboard/project/" + ref,
                      base + "/?token=example", base + "#route", base + "/../other", base + "/%20",
                      base + "/../../", ref + "x", "sb_secret_exampleonly"] {
            XCTAssertNil(ProjectShortcut.reference(input))
            for path in ProjectShortcut.Destination.allCases { XCTAssertNil(ProjectShortcut.link(input, path)) }
            XCTAssertNil(ProjectShortcut.keys(input))
        }
    }

    func testNavigationDoesNotAccumulateLoops() {
        var c = GuideCursor(topic: .start)
        c.choose(.server, related: true)
        c.choose(.existing, related: true)
        c.choose(.server, related: true)
        XCTAssertTrue(c.atStart)
        c.next()
        c.choose(.agent)
        XCTAssertEqual(c, GuideCursor(topic: .agent))
    }

    func testShortcutsAreStaticDocumentationOrScreenIdentifiers() throws {
        let local: Set<GuideRoute> = [.sync, .files, .bankForm, .agents, .boards, .month, .paired]
        let hosts = Set(["github.com", "enablebanking.com", "supabase.com", "cumulus.bennetk.com"])
        var encountered = Set<GuideRoute>()
        for topic in GuideTopic.allCases {
            for step in topic.pages { encountered.formUnion(step.links) }
        }
        XCTAssertEqual(encountered, Set(GuideRoute.allCases))
        for link in encountered {
            if local.contains(link) {
                XCTAssertNil(link.destination)
            } else {
                let url = try XCTUnwrap(link.destination)
                XCTAssertEqual(url.scheme, "https")
                XCTAssertTrue(hosts.contains(try XCTUnwrap(url.host)))
                XCTAssertNil(url.user)
                XCTAssertNil(url.password)
                XCTAssertNil(url.port)
                XCTAssertNil(url.query)
                XCTAssertNil(url.fragment)
            }
        }
        XCTAssertEqual(GuideRoute.enable.destination?.path, "/cp/applications")
        XCTAssertTrue(GuideTopic.server.pages[2].explanation.contains("CUMULUS_EMPTY"))
        XCTAssertTrue(GuideTopic.server.pages[2].explanation.contains("CUMULUS_READY_V1"))
        XCTAssertTrue(GuideTopic.bank.pages[1].explanation.contains("/kontur/callback"))
        XCTAssertTrue(GuideTopic.existing.pages.first?.links.contains(.files) == true)
    }
}

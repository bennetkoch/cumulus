"""Assemble a temporary SwiftPM test package. The Apple project is read only.

Never edit a test expectation here. Keep the platform adaptation explicit,
small, and fail if any boundary in the source files has moved.
"""
from pathlib import Path
import shutil

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
APP = REPO / "app"
CORE = Path("Sources/KonturCore")
CASES = Path("Tests/KonturCoreTests")

SOURCES = """
AgentBoard AgentControl AgentQuery Appearance BankSheet BoardChat BoardFacts BoardTools Camt ChatBrief Checkpoint Cloud
Commitment CumulusAPI CumulusController CumulusDocument EnableClient EnablePages Habits Handoff
Import Insights Language Ledger LedgerExchange Network ObservedExperiment
Pairing Planner Portfolio PrivateStore QuickCheck ReaderClient ReceiptLibrary
Routine SharedAPI SharedAnalysis SharedReport Sharing Transfers Transport
""".split()
APPLE_ONLY = {
    "AgentBoardDiskTests", "BankTests", "PersonalProjectionTests", "VaultTests",
}
EXAMPLES = """
bank.csv connector.json controls.json documents.json enable-page.json
normalize.csv views.json workspace.json
""".split()


def cut(src, start, end):
    if src.count(start) != 1 or src.count(end) != 1 or src.index(start) >= src.index(end):
        raise ValueError(f"Review the portable source boundary {start!r} to {end!r}")
    return src[src.index(start):src.index(end)]


def once(src, before, after):
    if src.count(before) != 1:
        raise ValueError(f"Review the platform substitution {before!r}")
    return src.replace(before, after)


def platform(path):
    s = path.read_text(encoding="utf-8")
    if path.stem == "CumulusController":
        # Neither the production initializer nor an implementation of
        # Keychain / user presence is available to this test package.
        s = once(s, cut(s, "    public init() {", "    init(disk: CumulusDevice"), "")
        s = once(s, "import Combine\n", "")
        s = once(s, "class CumulusController: ObservableObject {", "class CumulusController {")
        if s.count("@Published ") != 10:
            raise ValueError("Check controller observation changes")
        s = s.replace("@Published ", "")
    if path.stem == "CumulusMoveTests":
        s = once(s, "#if DEBUG && os(macOS)", "#if DEBUG && os(Linux)")
    if path.stem == "Network":
        s = cut(s, "import Foundation", "    private static func transmit(")
        # Keep the actual direct and cloud request guards. Replace only the
        # transport unavailable in FoundationNetworking, in the same file.
        s = s.rstrip() + "\n}\n\n" + (HERE / "Loopback.swift").read_text(encoding="utf-8")
    if "import CryptoKit" in s:
        s = once(s, "import CryptoKit", "import Crypto")
    if "URLRequest" in s and "import FoundationNetworking" not in s:
        s = "import FoundationNetworking\n" + s
    if "CFGetTypeID(" in s and "import CoreFoundation" not in s:
        s = "import CoreFoundation\n" + s
    if path.stem in ("Language", "LanguageTests"):
        s = once(s, "import os\n", "import Synchronization\n")
        s = once(s, "OSAllocatedUnfairLock(initialState: ", "Mutex(")
    if path.stem in ("CumulusTransferTests", "PersonalJournalTests"):
        # The child processes use Node.js and synthetic JSON via pipes.
        s = once(s, "#if os(macOS)", "#if os(macOS) || os(Linux)")
    return s


def models():
    def read(name):
        return (APP / CORE / (name + ".swift")).read_text(encoding="utf-8")

    raw = read("CumulusDevice")
    device = cut(raw, "/// Device-only", "\n#if DEBUG && targetEnvironment(simulator)")
    # Stage only the supplied-directory, injected-key actor. Keep its file
    # locks, permissions, authenticated records and stale-version checks.
    disk = cut(raw, "actor CumulusDevice {", "public enum CumulusLock {")
    disk = once(disk, cut(disk, "    init(\n", "        self.key = key"), """
    init(directory: URL, key: @escaping Lookup, eraseKey: @escaping @Sendable () throws -> Void) {
        self.directory = directory
""")
    disk = once(disk, cut(disk, "        var root = directory", "        let fd = Darwin.open(\n"), "")
    disk = disk.replace("Darwin.open(", "Glibc.open(").replace("Darwin.close(", "Glibc.close(")
    sheet = cut(read("CumulusFiles"), "extension CumulusDocument {", "private struct PortableFile:")
    setup = cut(read("CumulusSetup"), "/// Application links", "struct ServerSettingsImport: View")
    setup = once(setup, "ServerSettingsFile: FileDocument, Sendable", "ServerSettingsFile: Sendable")
    for start, end in [
        ("    static var readableContentTypes:", "    private static let limit"),
        ("    init(configuration:", "    static func read(from url:"),
        ("        let access = url.startAccessing", "        let meta = try url.resourceValues"),
    ]:
        setup = once(setup, cut(setup, start, end), "")
    return "\n".join(["import Foundation\nimport Crypto\nimport Glibc", device, disk, sheet, setup])


def stage(app):
    def copy(source, destination):
        destination.parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(source, destination)

    app.mkdir(mode=0o700)
    copy(HERE / "Package.swift", app / "Package.swift")
    (app / CORE).mkdir(parents=True)
    (app / CASES).mkdir(parents=True)
    for name in SOURCES:
        rel = CORE / (name + ".swift")
        (app / rel).write_text(platform(APP / rel), encoding="utf-8")
    (app / CORE / "Models.swift").write_text(models(), encoding="utf-8")
    for source in sorted((APP / CASES).glob("*.swift")):
        if source.stem not in APPLE_ONLY:
            (app / CASES / source.name).write_text(platform(source), encoding="utf-8")
    for item in EXAMPLES:
        copy(APP / "examples" / item, app / "examples" / item)
    copy(HERE / "SampleMCP.swift", app / "Sources/SampleMCP/SampleMCP.swift")
    copy(REPO / "tests/integration/BackupProbe.swift", app / "Sources/BackupProbe/BackupProbe.swift")
    copy(APP / "scripts/rls-check.mjs", app / ".build/client/rls-check.mjs")
    sql = "supabase/migrations/20261227112645_kontur_snapshots.sql"
    copy(APP / sql, app / sql)
    # Node follows the reviewed repository's test modules via their real paths.
    (app.parent / "tests").symlink_to(REPO / "tests", target_is_directory=True)
    (app.parent / "node_modules").symlink_to(REPO / "node_modules", target_is_directory=True)

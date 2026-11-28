import Foundation
import Testing

/// T2 (fable-review, 2026-11-28 12:19): the engine's test seams are process-wide variables. Every suite
/// that sets one is nested in `ChokePointSeamSuites`, which is serialized. A test added later that sets a
/// seam somewhere else would bring back two seam-setting tests running at once; this reads the suite's own
/// source files and fails if one does. It reads files only.
@Suite struct SeamFenceTests {
    @Test func everyTestThatSetsASeamIsInTheSerializedParent() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        try #require(files.count > 5, "precondition: the test sources were found at \(folder.path)")
        var setters: [String] = []
        for file in files where file.lastPathComponent != "SeamFenceTests.swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            let sets = source.split(separator: "\n").contains { line in
                line.range(of: #"UserFiles\.between[A-Za-z]+\s*="#, options: .regularExpression) != nil
            }
            guard sets else { continue }
            setters.append(file.lastPathComponent)
            #expect(source.contains("extension ChokePointSeamSuites {"),
                    "\(file.lastPathComponent) sets an engine seam outside the serialized parent suite")
        }
        print("SEAM-FENCE-NOTE: files that set a seam: \(setters.sorted())")
        #expect(setters.sorted() == ["MoverAuthorityTests.swift", "RefusalHonestyTests.swift"],
                "the list of files that set a seam changed: check that each is inside ChokePointSeamSuites, then update this list")
    }
}

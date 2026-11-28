import Testing
@testable import SquaredAwayCore

@Suite struct PlaceholderTests {
    @Test func issueBlockingClassification() {
        #expect(PlanItem.Issue.sourceMissing.isBlocking)
        #expect(!PlanItem.Issue.caseOnlyRename.isBlocking)
    }
}

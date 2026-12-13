import Testing
@testable import PalierIA

struct AppNavigationTests {
    @Test func discoveryModeHidesTrainerDestinations() {
        let sections = AppNavigationSection.visibleSections(trainerModeEnabled: false)
        let destinations = sections
            .flatMap(\.destinations)

        #expect(sections.first?.destinations.first == .diagnostic)
        #expect(destinations.allSatisfy { !$0.isTrainerOnly })
        #expect(!destinations.contains(.demoOperator))
    }

    @Test func trainerModeKeepsEveryScreenReachable() {
        let destinations = AppNavigationSection.visibleSections(trainerModeEnabled: true)
            .flatMap(\.destinations)

        #expect(Set(destinations) == Set(AppDestination.allCases))
    }

    @Test func trainerDestinationsAreExplicit() {
        let trainerDestinations = Set(AppDestination.allCases.filter(\.isTrainerOnly))

        #expect(trainerDestinations == [.staircase, .mirror, .demoOperator])
    }
}

// Test runner entry point. Aggregates the suites and runs them, then
// exits with a non-zero status if anything failed.

import Foundation

@main
struct TestMain {
    static func main() {
        let allTests: [MiniTest] =
            GeometryTests.all
            + CartoonCatTests.all
            + PetViewTests.all
            + PetControllerTests.all

        exit(MiniTestRunner.run(allTests))
    }
}

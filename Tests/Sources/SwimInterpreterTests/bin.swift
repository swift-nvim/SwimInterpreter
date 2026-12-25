import Foundation
import TestFlows

@main
enum SwimInterpreterTestCLI {
    static func main() async {
        await TestFlowCLI.run(SurfaceInterpreterTests.suite)
    }
}

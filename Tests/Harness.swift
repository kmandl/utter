import Foundation

/// Global failure counter and failure list of the mini test framework.
var testFailures: [String] = []
private var currentSuite = ""

func check(_ cond: Bool, _ name: String, file: String = #file, line: Int = #line) {
    if !cond {
        let f = (file as NSString).lastPathComponent
        testFailures.append("\(currentSuite)/\(name) (\(f):\(line))")
    }
}

func run(_ suite: String, _ body: () -> Void) {
    currentSuite = suite
    body()
}

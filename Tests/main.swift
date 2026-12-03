import Foundation

textFilterTests()
pressTrackerTests()
hotkeyTests()
l10nTests()
modelPolicyTests()

if testFailures.isEmpty {
    print("All tests passed")
} else {
    for f in testFailures { print("FAIL: \(f)") }
    print("\(testFailures.count) test(s) failed")
    exit(1)
}

import Foundation

func modelPolicyTests() {
    run("ModelPolicy") {
        check(ModelPolicy.fallback(afterHTTPStatus: 429, from: .quality) == .volume, "fallback429Quality")
        check(ModelPolicy.fallback(afterHTTPStatus: 429, from: .volume) == nil, "noFallbackFromVolume")
        check(ModelPolicy.fallback(afterHTTPStatus: 500, from: .quality) == nil, "noFallbackOther")
        check(CleanupModel(rawValue: "openai/gpt-oss-20b") == .volume, "rawValueRoundTrip")
    }
}

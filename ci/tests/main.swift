@main
struct LogicTests {
    static func main() {
        var failures = 0
        for (name, test) in allTests {
            if let message = test() { print("FAIL \(name): \(message)"); failures += 1 } else { print("ok   \(name)") }
        }
        if failures > 0 { fatalError("\(failures) test(s) failed") }
        print("all \(allTests.count) tests passed")
    }
}

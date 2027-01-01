// AFM system-capabilities POC for issue #102.
// Build: xcrun swiftc -parse-as-library -target arm64-apple-macos26.0 tools/afm_system_tools_poc.swift -o /tmp/afm_poc
// Run:   /tmp/afm_poc
// Note: UNUserNotificationCenter requires a real app bundle; bare CLI skips it.
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif
import EventKit
import UserNotifications
import CoreLocation
#if canImport(WeatherKit)
import WeatherKit
#endif

#if canImport(FoundationModels) && compiler(>=6.0)
@available(macOS 26.0, *)
@Generable
struct CalcArgs {
    var expression: String
}

@available(macOS 26.0, *)
struct CalculatorTool: Tool {
    let name = "calculate"
    let description = "Evaluate a deterministic arithmetic expression (numbers, + - * / parentheses)."
    func call(arguments: CalcArgs) async throws -> String {
        print("TOOL_CALLED calculate", arguments.expression)
        let cleaned = arguments.expression.filter { "0123456789.+-*/() ".contains($0) }
        let expr = NSExpression(format: cleaned)
        if let value = expr.expressionValue(with: nil, context: nil) {
            return "calculate(\(cleaned)) = \(value)"
        }
        return "calculate error"
    }
}
#endif

@main
struct Probe {
    static func main() async {
        print("=== System capability probe ===")
        print("EventKit event auth status:", EKEventStore.authorizationStatus(for: .event).rawValue)
        print("EventKit reminder auth status:", EKEventStore.authorizationStatus(for: .reminder).rawValue)
        print("CoreLocation services enabled:", CLLocationManager.locationServicesEnabled())
        print("UserNotifications: requires app bundle (UNUserNotificationCenter unavailable in bare CLI)")
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *) {
            print("AFM availability:", SystemLanguageModel.default.availability)
            let session = LanguageModelSession(tools: [CalculatorTool()],
                instructions: "You are a test assistant. Use provided tools when asked to calculate. Answer concisely.")
            do {
                let response = try await session.respond(to: "Compute 2+2*3 using the calculate tool.")
                print("AFM response:", response.content)
            } catch {
                print("AFM respond error:", error)
            }
        }
        #else
        print("FoundationModels not available in SDK")
        #endif
        #if canImport(WeatherKit)
        print("WeatherKit framework imported")
        #endif
    }
}

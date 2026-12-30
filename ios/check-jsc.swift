// Run the exact same benchmark in the JavaScriptCore framework shipped with macOS.
import Foundation
import JavaScriptCore
let js = JSContext()!
let now: @convention(block) () -> Double = { ProcessInfo.processInfo.systemUptime * 1000 }
js.setObject(now, forKeyedSubscript:"clock" as NSString)
js.exceptionHandler = { _, exception in
    print(exception?.toString() ?? "JS error")
    print(exception?.objectForKeyedSubscript("stack")?.toString() ?? "")
    exit(1)
}
let body = try String(contentsOfFile:CommandLine.arguments[1], encoding:.utf8)
let output = js.evaluateScript("const performance = {now: clock};\n" + body)!
print(output.toString()!)

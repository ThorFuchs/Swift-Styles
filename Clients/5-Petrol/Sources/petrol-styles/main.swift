// SPDX-License-Identifier: Apache-2.0
// petrol-styles <example-dir> <out-dir> [--font-root <Swift-Fonts checkout>]
import Foundation
import PetrolScenario

var arguments = Array(CommandLine.arguments.dropFirst())
var fontRoot: URL?
if let index = arguments.firstIndex(of: "--font-root"), index + 1 < arguments.count {
    fontRoot = URL(fileURLWithPath: arguments[index + 1])
    arguments.removeSubrange(index...(index + 1))
}
guard arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: petrol-styles <example-dir> <out-dir> [--font-root <dir>]\n".utf8))
    exit(64)
}
do {
    let summary = try PetrolScenario.run(
        example: URL(fileURLWithPath: arguments[0]), output: URL(fileURLWithPath: arguments[1]), fontRoot: fontRoot)
    print(summary.lines.joined(separator: "\n"))
    exit(summary.failures.isEmpty ? 0 : 1)
} catch {
    FileHandle.standardError.write(Data("petrol-styles: \(error)\n".utf8))
    exit(1)
}

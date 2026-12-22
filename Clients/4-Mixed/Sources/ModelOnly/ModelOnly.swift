// SPDX-License-Identifier: Apache-2.0
import DocumentStyles

public func themeCount() throws -> Int {
    try BuiltinThemes.all.map { try ResolvedTheme($0) }.count
}

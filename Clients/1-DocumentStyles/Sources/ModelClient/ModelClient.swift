// SPDX-License-Identifier: Apache-2.0
import DocumentStyles

/// Style identity prefixes of all built-in themes, resolved without any font provider.
public func builtinIdentityPrefixes() throws -> [String] {
    try BuiltinThemes.all.map { String(try ResolvedTheme($0).styleIdentity.prefix(10)) }
}

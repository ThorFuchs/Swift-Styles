// SPDX-License-Identifier: Apache-2.0
// The compatibility facade keeps the import name `DesignTokens`. Without the
// trait FontResolution it is only the portable reader: the published
// `TokenValue`/`Theme`/`resolve(context:)` API is absent (a compile error at the
// use site), never present with another meaning or encoding.
@_exported import DesignTokensCore

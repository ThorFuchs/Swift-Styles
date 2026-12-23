// SPDX-License-Identifier: Apache-2.0
import DocumentStyles
import Foundation

enum Digest {
    static func hex(_ data: Data) -> String { SHA256Digest.hex(of: data) }
}

import Foundation

/// .bin 小端讀取（不越界回 0）。
enum PrefsBinaryReader {
    static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        // loadUnaligned：.bin 的 offset 不保證 4-byte 對齊，對齊讀取會 trap
        // （與 IM 端 WikiCorpus.swift 同款）
        return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self).littleEndian }
    }
    static func u16(_ data: Data, _ offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt16.self).littleEndian }
    }
}

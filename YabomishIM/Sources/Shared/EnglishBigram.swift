import Foundation

/// 英文 next-word bigram 查詢(Norvig count_2w → tools/build_wbmm.py english_2w → WBMM)。
/// 格式與 WikiCorpus 的詞級 bin 相同;獨立小件是刻意不動服役中的 WikiCorpus,
/// 日後若再加第三個 WBMM 消費者,應抽共用 WBMMStore——現在不為未來買單。
final class EnglishBigram {
    static let shared = EnglishBigram()

    private var data: Data?
    private var keyCount = 0
    private var keyIndexOff = 0
    private var valIndexOff = 0

    private init() { load() }

    func reload() { load() }

    private func load() {
        data = nil; keyCount = 0; keyIndexOff = 0; valIndexOff = 0
        let shared = AppConstants.sharedDir + "/english_bigram.bin"
        let path: String?
        if FileManager.default.fileExists(atPath: shared) {
            path = shared
        } else {
            path = Bundle.main.path(forResource: "english_bigram", ofType: "bin")
        }
        guard let p = path,
              let d = try? Data(contentsOf: URL(fileURLWithPath: p), options: .mappedIfSafe),
              d.count >= 16, d[0] == 0x57, d[1] == 0x42, d[2] == 0x4D, d[3] == 0x4D else { return }
        let kc = Int(d.u32(4)), ki = Int(d.u32(8)), vi = Int(d.u32(12))
        guard ki >= 16, ki < vi, vi <= d.count, kc >= 0, kc <= (vi - ki) / 12 else { return }
        keyCount = kc; keyIndexOff = ki; valIndexOff = vi
        data = d
    }

    /// 精確二分查前一詞的接續候選(已按語料頻率排序)。
    func nextWords(after word: String, limit: Int = 6) -> [String] {
        guard let d = data, keyCount > 0 else { return [] }
        let target = Array(word.utf8)
        var lo = 0, hi = keyCount - 1
        while lo <= hi {
            let mid = (lo + hi) / 2
            let entryOff = keyIndexOff + mid * 12
            guard entryOff + 12 <= d.count else { return [] }
            let strOff = Int(d.u32(entryOff))
            let strLen = Int(d.u16(entryOff + 4))
            guard strOff + strLen <= d.count else { return [] }
            var cmp = 0
            let n = min(strLen, target.count)
            for i in 0..<n {
                if d[strOff + i] != target[i] { cmp = d[strOff + i] < target[i] ? -1 : 1; break }
            }
            if cmp == 0, strLen != target.count { cmp = strLen < target.count ? -1 : 1 }
            if cmp == 0 {
                let valStart = Int(d.u32(entryOff + 6))
                let valCount = min(Int(d.u16(entryOff + 10)), max(0, limit))
                var r: [String] = []
                for i in 0..<valCount {
                    let vOff = valIndexOff + (valStart + i) * 6
                    guard vOff + 6 <= d.count else { break }
                    let vStrOff = Int(d.u32(vOff))
                    let vStrLen = Int(d.u16(vOff + 4))
                    guard vStrOff + vStrLen <= d.count else { continue }
                    if let s = String(data: d[vStrOff..<(vStrOff + vStrLen)], encoding: .utf8) { r.append(s) }
                }
                return r
            } else if cmp < 0 { lo = mid + 1 } else { hi = mid - 1 }
        }
        return []
    }
}

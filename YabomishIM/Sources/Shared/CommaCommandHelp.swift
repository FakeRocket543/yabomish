import Foundation

/// Static help text for the `,,H` command and shared command descriptions.
/// Extracted from InputEngine to keep the engine a pure state machine.
enum CommaCommandHelp {
    static func helpText(suggestCommands: Bool, commandLeader: String = ",,") -> String {
        let leader = commandLeader.count == 2 ? commandLeader : ",,"
        let sgxHelp = suggestCommands
            ? "• ,,SG 聯想開關\n• ,,Xxx 切換語境  ,,XS 儲存  ,,XI 顯示\n"
            : ""
        #if os(macOS)
        let appNavHelp = "• ,,B 切回上一個 app  ,,F 切回下一個 app\n"
        #else
        let appNavHelp = ""
        #endif
        // variant-matrix: MINIMAL 編譯剔除的模式/LLM 指令家族,說明同步不宣傳
        #if MINIMAL
        let modeHelp = ""
        let queryHelp = ""
        let llmHelp = ""
        #else
        let modeHelp = "• ,,T 繁體  ,,S 簡體  ,,J 日文\n• ,,SP 速打  ,,SL 慢打\n• ,,TS 繁→簡  ,,ST 簡→繁\n"
        let queryHelp = "• ,,ZH 注音查碼  ,,TO 同音字\n• ,,PYS 拼音(簡)  ,,PYT 拼音(繁)\n"
        let llmHelp = "• ,,AI 開 AI 輸入窗(Enter 送出)/,,AI〈prompt〉直送\n• ,,PR 預設 prompt 選擇器/,,IG 等 preset 碼直接啟用\n• ,,SUM 摘要（預設繁中三行）；,,SUMTW／,,SUMUS／,,SUMJP 可在設定→AI→一鍵指令匯入範本\n• ,,FM AFM 補句開關\n"
        #endif
        // nano/stable 雙變體皆有設定程式(nano 為 MINIMAL 編譯變體),,,P 兩邊都是活指令
        let prefsHelp = "• ,,P 打開設定程式\n"
        let text = """
        【Yabomish 輸入法 使用指南】

        ▎基本輸入
        • 輸入字根碼後按空白鍵送出
        • V/R/S/F 快速選第 2/3/4/5 個候選字
        • 數字鍵 1-9 選字（多候選時）

        ▎空白鍵手勢
        • 左右滑：循環切換 Yabomish→英文→數字→符號
        • 上滑：中↔英快速切換
        • 右上滑：注音查碼
        • 左上滑：同音字查詢

        ▎鍵盤切換
        • [123]：切到數字符號頁
        • [符]：切到數字頁（嘸蝦米第三行）
        • [嘸/英]：從數字符號頁回到字母頁

        ▎特殊指令（輸入 ,, 開頭）
        \(modeHelp)\(queryHelp)• ,,RS 重置字頻  ,,RL 重載字表  ,,RP 固定窗歸位
        • ,,LH 查字歷史  ,,RH 清除查字歷史
        • ,,PIN 固定同碼字排序  ,,UNPINx 解除
        \(llmHelp)\(sgxHelp)\(appNavHelp)\(prefsHelp)• ,,H 顯示本說明

        ▎剪貼簿處理
        • ,,V 貼上純文字（去格式）
        • ,,VT 貼上簡→繁  ,,VS 貼上繁→簡（含台灣用語還原）  ,,VA 自動判斷簡繁＋台灣用語，圖片剪貼簿改走 OCR
        • ,,TR 系統翻譯剪貼簿文字（只有圖片時先 OCR 再翻譯；目標語言：設定 → 翻譯；可加 ,,TRen／,,TRus／,,TRtw／,,TRcn／,,TRja 指定本次目標）
        • 翻譯／OCR 長文、慢速或焦點切換：結果放剪貼簿，按 Cmd+V 貼上（或 ,,V）；途中剪貼簿變更則不覆寫、不貼上

        ▎自訂指令
        • 設定檔：~/Library/Application Support/Yabomish/commands.json
        • 型別：text 展開文字／shell 執行指令／open 開啟 app／hermes 送本機 agent
        • ,,RL 重載字表及自訂指令

        ▎候選字區
        • 空閒時顯示目前輸入法模式
        • 空閒時左方出現貼上鍵（剪貼簿有內容時）
        • 候選字超過 10 個時可展開為網格

        ▎高度調整
        • 拖拉候選字區上緣可調整鍵盤高度
        • 設定頁可用滑桿調整（以螢幕百分比儲存）
        """
        return leader == ",," ? text : text.replacingOccurrences(of: ",,", with: leader)
    }

    /// Mode map shared by dispatch and switchToMode.
    static let modeMap: [String: InputEngine.InputMode] = [
        "t": .t, "s": .s, "sp": .sp, "sl": .sl, "ts": .ts, "st": .st, "j": .j
    ]
}

import Foundation

// ล้างข้อความที่ก๊อปจาก PDF: ต่อบรรทัดที่ถูกตัดกลางประโยคให้ติดกัน แต่ยังเก็บย่อหน้าและรายการไว้
func cleanCopiedText(_ raw: String) -> String {
    var text = raw.replacingOccurrences(of: "\r\n", with: "\n")
    for (from, to) in [("\r", "\n"), ("\u{2028}", "\n"), ("\u{2029}", "\n\n"), ("\u{0C}", "\n"),
                       ("\u{00AD}\n", ""), ("\u{00AD}", ""), ("\u{00A0}", " "),
                       ("ﬁ", "fi"), ("ﬂ", "fl"), ("ﬀ", "ff"), ("ﬃ", "ffi"), ("ﬄ", "ffl")] {
        text = text.replacingOccurrences(of: from, with: to)
    }

    func matches(_ line: String, _ pattern: String) -> Bool {
        line.range(of: pattern, options: .regularExpression) != nil
    }
    func isThai(_ character: Character?) -> Bool {
        character?.unicodeScalars.first.map { (0x0E00...0x0E7F).contains($0.value) } ?? false
    }

    var result = ""
    var blank = false
    for piece in text.components(separatedBy: "\n") {
        let line = piece.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        if line.isEmpty {
            blank = true
            continue
        }
        defer { blank = false }
        if result.isEmpty {
            result = line
            continue
        }

        let listItem = matches(line, "^([•●▪◦‣*–-] |\\(?[0-9]{1,2}[.)] |\\(?[a-zA-Z][.)] )")
        let sentenceEnded = matches(result, "[.!?:][\"'”’)\\]]*$")
        let continues = matches(line, "^[a-z]")

        if listItem {
            result += "\n" + line
        } else if blank && (sentenceEnded || !continues) {
            result += "\n\n" + line
        } else if matches(result, "[A-Za-z]-$") && continues {
            result.removeLast()  // คำที่ถูกตัดด้วยขีดท้ายบรรทัด
            result += line
        } else if result.hasSuffix(":") {
            result += "\n" + line
        } else if isThai(result.last) && isThai(line.first) {
            result += line  // ภาษาไทยไม่เว้นวรรคระหว่างคำ
        } else {
            result += " " + line
        }
    }
    return result
}

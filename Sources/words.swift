import Foundation

// เทียบประโยคอังกฤษแบบยุติธรรม: ตัวพิมพ์ วรรคตอน คำย่อ และตัวเลข ไม่ถือว่าผิด

func normalizedWords(_ text: String) -> [String] {
    text.lowercased()
        .replacingOccurrences(of: "’", with: "'")
        .replacingOccurrences(of: "‘", with: "'")
        .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'")).inverted)
        .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
        .filter { !$0.isEmpty }
}

private let sameAs: [String: [String]] = {
    var map: [String: [String]] = [
        "i'm": ["i", "am"], "let's": ["let", "us"], "can't": ["can", "not"], "cannot": ["can", "not"],
        "won't": ["will", "not"], "gonna": ["going", "to"], "wanna": ["want", "to"], "gotta": ["got", "to"],
        "ok": ["okay"], "mom": ["mum"],
    ]
    for word in ["do", "does", "did", "is", "are", "was", "were", "have", "has", "had", "could", "should", "would", "must"] {
        map[word + "n't"] = [word, "not"]
    }
    for word in ["you", "we", "they"] { map[word + "'re"] = [word, "are"] }
    for word in ["i", "you", "we", "they"] { map[word + "'ve"] = [word, "have"] }
    for word in ["i", "you", "he", "she", "it", "we", "they", "that", "there"] {
        map[word + "'ll"] = [word, "will"]
        map[word + "'d"] = [word, "would"]
    }
    for word in ["he", "she", "it", "that", "there", "here", "what", "who", "where", "how"] { map[word + "'s"] = [word, "is"] }
    let numbers = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
    for (value, word) in numbers.enumerated() { map[word] = [String(value)] }
    for (index, word) in ["twenty", "thirty", "forty", "fifty", "sixty"].enumerated() { map[word] = [String((index + 2) * 10)] }
    return map
}()

private func keys(_ word: String) -> [String] { sameAs[word] ?? [word] }

func sameSentence(_ a: String, _ b: String) -> Bool {
    let left = normalizedWords(a).flatMap(keys)
    return !left.isEmpty && left == normalizedWords(b).flatMap(keys)
}

// เทียบทีละคำ (ลำดับร่วมที่ยาวที่สุด) คืนคำของต้นฉบับพร้อมบอกว่าตรงไหม
func compare(expected: String, actual: String) -> [(word: String, ok: Bool)] {
    let words = normalizedWords(expected)
    // หนึ่งคำอาจแตกเป็นหลายส่วน เช่น i'm = i + am จึงจำไว้ว่าส่วนไหนเป็นของคำไหน
    let a = words.enumerated().flatMap { index, word in keys(word).map { (key: $0, owner: index) } }
    let b = normalizedWords(actual).flatMap(keys)
    var length = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
    for i in a.indices.reversed() {
        for j in b.indices.reversed() {
            length[i][j] = a[i].key == b[j] ? length[i + 1][j + 1] + 1 : max(length[i + 1][j], length[i][j + 1])
        }
    }
    var missed = Set<Int>()
    var i = 0, j = 0
    while i < a.count {
        if j < b.count && a[i].key == b[j] {
            i += 1; j += 1
        } else if j < b.count && length[i][j + 1] >= length[i + 1][j] {
            j += 1
        } else {
            missed.insert(a[i].owner); i += 1
        }
    }
    return words.enumerated().map { ($0.element, !missed.contains($0.offset)) }
}

// สองคำออกเสียงใกล้กันจนเครื่องฟังสลับได้ไหม เช่น board กับ bored, sea กับ see
func soundsAlike(_ a: String, _ b: String) -> Bool {
    func sound(_ text: String) -> String {
        var word = normalizedWords(text).joined()
        for (from, to) in [("ph", "f"), ("gh", ""), ("kn", "n"), ("wr", "r"), ("ck", "k"), ("c", "k"), ("z", "s")] {
            word = word.replacingOccurrences(of: from, with: to)
        }
        var result = ""
        for (index, letter) in word.enumerated() {
            if "aeiouyhw".contains(letter) {
                if index == 0 && "aeiou".contains(letter) { result.append("a") }
            } else if result.last != letter {
                result.append(letter)
            }
        }
        return result
    }
    guard normalizedWords(a).count == 1, normalizedWords(b).count == 1 else { return false }
    return sound(a) == sound(b)
}

// จำนวนตัวอักษรที่ต่างกัน ใช้บอกว่าสะกดพลาดนิดเดียว
func editDistance(_ a: String, _ b: String) -> Int {
    let a = Array(a.lowercased()), b = Array(b.lowercased())
    var row = Array(0...b.count)
    for i in a.indices {
        var previous = row[0]
        row[0] = i + 1
        for j in b.indices {
            let next = min(row[j + 1] + 1, row[j] + 1, previous + (a[i] == b[j] ? 0 : 1))
            previous = row[j + 1]
            row[j + 1] = next
        }
    }
    return row[b.count]
}

import Foundation

/// Serbian Latin to Cyrillic and back.
enum Transliterator {
    /// Text with any Cyrillic becomes Latin; otherwise it becomes Cyrillic.
    static func switched(_ text: String) -> String {
        hasCyrillic(text) ? toLatin(text) : toCyrillic(text)
    }

    static func hasCyrillic(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
    }

    private static let pairs: [(latin: String, cyrillic: Character)] = [
        ("a", "а"), ("b", "б"), ("v", "в"), ("g", "г"), ("d", "д"), ("đ", "ђ"), ("e", "е"), ("ž", "ж"),
        ("z", "з"), ("i", "и"), ("j", "ј"), ("k", "к"), ("l", "л"), ("lj", "љ"), ("m", "м"), ("n", "н"),
        ("nj", "њ"), ("o", "о"), ("p", "п"), ("r", "р"), ("s", "с"), ("t", "т"), ("ć", "ћ"), ("u", "у"),
        ("f", "ф"), ("h", "х"), ("c", "ц"), ("č", "ч"), ("dž", "џ"), ("š", "ш"),
    ]
    private static let latinOf = Dictionary(uniqueKeysWithValues: pairs.map { ($0.cyrillic, $0.latin) })
    private static let cyrillicOf = Dictionary(uniqueKeysWithValues: pairs.map { ($0.latin, $0.cyrillic) })

    /// Beginnings of words, and parts of them, where nj, lj or dž are two letters.
    private static let split = [
        "injekc", "injekt", "konjug", "konjunk", "vanjezič", "tanjug", "nadžive", "nadživ", "nadžnj", "nadžup",
        "odžal", "odživ", "odžvak", "podžanr", "podžup", "predživot",
    ]

    static func toLatin(_ text: String) -> String {
        let characters = Array(text)
        var result = ""
        for (index, character) in characters.enumerated() {
            let lower = Character(character.lowercased())
            guard let latin = latinOf[lower] else {
                result.append(character)
                continue
            }
            if character == lower {
                result += latin
            } else if latin.count == 1 {
                result += latin.uppercased()
            } else {
                // ЊЕГОШ is NJEGOŠ but Његош is Njegoš.
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                let previous = index > 0 ? characters[index - 1] : nil
                let isShouting = next.map { $0.isLetter ? $0.isUppercase : previous?.isUppercase == true } ?? (previous?.isUppercase == true)
                result += isShouting ? latin.uppercased() : latin.prefix(1).uppercased() + latin.dropFirst()
            }
        }
        return result
    }

    /// Links, addresses and words with q, w, x or y stay as they are.
    static func toCyrillic(_ text: String) -> String {
        var result = "", token = ""
        for character in text.precomposedStringWithCanonicalMapping {
            if character.isWhitespace {
                result += cyrillic(token: token)
                result.append(character)
                token = ""
            } else {
                token.append(character)
            }
        }
        return result + cyrillic(token: token)
    }

    private static func cyrillic(token: String) -> String {
        if token.contains("@") || token.contains("://") || token.lowercased().hasPrefix("www.") { return token }
        // A dot inside a word is an address: primer.rs, but not "d.o.o."
        let inner = token.trimmingCharacters(in: .punctuationCharacters)
        if !inner.contains("/"), inner.split(separator: ".").count == 2, let end = inner.split(separator: ".").last,
           ["rs", "com", "org", "net", "eu", "me", "ba", "hr"].contains(end.lowercased()) { return token }
        var result = "", word = ""
        for character in token {
            if character.isLetter {
                word.append(character)
            } else {
                result += cyrillic(word: word)
                result.append(character)
                word = ""
            }
        }
        return result + cyrillic(word: word)
    }

    private static func cyrillic(word: String) -> String {
        let letters = Array(word), lower = letters.map { Character($0.lowercased()) }
        guard !lower.contains(where: { "qwxy".contains($0) }) else { return word }
        // Positions where a pair is two letters after all.
        var apart: Set<Int> = []
        let whole = String(lower)
        for part in split {
            guard let range = whole.range(of: part), let pair = part.range(of: "nj") ?? part.range(of: "dž") else { continue }
            apart.insert(whole.distance(from: whole.startIndex, to: range.lowerBound) + part.distance(from: part.startIndex, to: pair.lowerBound))
        }
        var result = "", index = 0
        while index < letters.count {
            if index + 1 < letters.count, !apart.contains(index), let joined = cyrillicOf[String(lower[index...index + 1])] {
                result += letters[index].isUppercase ? String(joined).uppercased() : String(joined)
                index += 2
                continue
            }
            if let single = cyrillicOf[String(lower[index])] {
                result += letters[index].isUppercase ? String(single).uppercased() : String(single)
            } else {
                result.append(letters[index])
            }
            index += 1
        }
        return result
    }
}

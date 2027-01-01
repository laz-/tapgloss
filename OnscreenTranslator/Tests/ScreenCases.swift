import UIKit

/// Screens that must keep translating well, one for every kind of page that
/// has gone wrong. `GeneratedScreenTests` runs them all on each push.
///
/// To add a bug seen on a phone, draw what was on the screen with made-up text
/// (this repository is public, so never use the real screenshot), list the
/// exact texts that should reach the translator in `sends`, and add the case to
/// `all`.
struct ScreenCase {
    let name: String
    /// Code of the language on the screen. It is translated into English.
    let language: String
    let image: CGImage
    /// Exactly what should reach the translator, in any order. Text that isn't
    /// listed, such as prices, must stay as it is.
    let sends: [String]
    /// Texts from `sends` whose translations stay centered where the original was.
    var centered: [String] = []
    /// Texts from `sends` whose translations stay at the original's right edge.
    var atRightEdge: [String] = []
    /// Texts from `sends` that Vision misreads, so only the count is checked.
    var misread: Set<String> = []
    /// False where the result can't be read back reliably.
    var isReadable = true

    static let all: [ScreenCase] = [
        menu, trail, chat(dark: false), chat(dark: true), alert, settings(dark: false), settings(dark: true),
        shop, thaiArticle, picture, koreanComic, koreanWithLatinLine, japaneseWithLatinLine
    ] + everyday

    // MARK: - Sample screenshots

    /// On the phone its prices were blanked out.
    static let menu = ScreenCase(name: "menu", language: "ja", image: sample("SampleMenu"), sends: [
        "本日のメニュー", "駅前の小さな喫茶店です。ごゆっくりどうぞ。", "朝のセット",
        "午前十一時まで、お飲み物にトーストとゆで卵が付きます。",
        "ブレンドコーヒー", "苦みが少なく、飲みやすい味", "抹茶ラテ", "温かい、または冷たい一杯",
        "厚切りバタートースト", "はちみつを無料で追加できます", "いちごのケーキ", "数に限りがあります",
        "お会計は席でどうぞ。カードも使えます。"
    ], misread: ["抹茶ラテ"])

    /// On the phone each line was translated by itself, and the headings lost
    /// their look.
    static let trail = ScreenCase(name: "trail", language: "es", image: sample("SampleTrail"), sends: [
        "El sendero del lago",
        "Un paseo tranquilo entre pinos, con bancos para descansar y una vista del valle al final.",
        "Distancia", "6 kilómetros", "Duración", "Dos horas", "Dificultad", "Fácil", "Antes de salir",
        "Lleva agua y una chaqueta. Por la tarde hace frío, incluso en verano.", "Cómo llegar",
        "El autobús sale de la plaza cada treinta minutos. El último vuelve a las ocho."
    ], atRightEdge: ["6 kilómetros", "Dos horas", "Fácil"])

    private static func sample(_ name: String) -> CGImage {
        let url = Bundle(for: Screen.self).url(forResource: name, withExtension: "png")!
        return UIImage(data: try! Data(contentsOf: url))!.cgImage!
    }

    // MARK: - Drawn screens

    static func chat(dark: Bool) -> ScreenCase {
        let screen = Screen(background: dark ? .black : .white)
        let bubble = dark ? UIColor(white: 0.15, alpha: 1) : UIColor(white: 0.91, alpha: 1)
        screen.card(CGRect(x: 48, y: 90, width: 760, height: 190), bubble)
        screen.text("¿Vienes a cenar con nosotros", x: 90, y: 120, size: 48, color: dark ? .white : .black)
        screen.text("esta noche después del cine?", x: 90, y: 180, size: 48, color: dark ? .white : .black)
        screen.card(CGRect(x: 560, y: 330, width: 598, height: 130), .systemBlue)
        screen.text("Sí, llego a las nueve.", x: 602, y: 365, size: 48, color: .white)
        return ScreenCase(name: dark ? "chat-dark" : "chat", language: "es", image: screen.image, sends: [
            "¿Vienes a cenar con nosotros esta noche después del cine?", "Sí, llego a las nueve."
        ])
    }

    /// The title once lost its centering, because it happened to start near the
    /// same place as the message under it.
    static var alert: ScreenCase {
        let screen = Screen(background: UIColor(white: 0.6, alpha: 1))
        screen.card(CGRect(x: 203, y: 300, width: 800, height: 620), .white)
        screen.text("¿Borrar esta foto?", center: 603, y: 360, size: 51, bold: true)
        screen.text("La foto se borrará de todos", center: 603, y: 450, size: 39)
        screen.text("tus dispositivos.", center: 603, y: 500, size: 39)
        screen.card(CGRect(x: 253, y: 620, width: 330, height: 120), UIColor(white: 0.9, alpha: 1))
        screen.text("Cancelar", center: 418, y: 652, size: 45)
        screen.card(CGRect(x: 623, y: 620, width: 330, height: 120), .systemRed)
        screen.text("Borrar", center: 788, y: 652, size: 45, color: .white)
        let texts = ["¿Borrar esta foto?", "La foto se borrará de todos tus dispositivos.", "Cancelar", "Borrar"]
        return ScreenCase(name: "alert", language: "es", image: screen.image, sends: texts, centered: texts)
    }

    static func settings(dark: Bool) -> ScreenCase {
        let screen = Screen(background: dark ? .black : UIColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1))
        let card = dark ? UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1) : .white
        screen.card(CGRect(x: 48, y: 100, width: 1110, height: 600), card)
        let rows = [("Idioma", "Español"), ("Notificaciones", "Activadas"), ("Ubicación", "Nunca"), ("Brillo", "75%")]
        for (row, (label, value)) in rows.enumerated() {
            let y = 148 + CGFloat(row) * 150
            screen.text(label, x: 96, y: y, size: 51, color: dark ? .white : .black)
            screen.text(value, right: 1110, y: y, size: 51, color: .systemGray)
            if row > 0 { screen.card(CGRect(x: 96, y: y - 48, width: 1062, height: 2), .systemGray3, radius: 0) }
        }
        return ScreenCase(name: dark ? "settings-dark" : "settings", language: "es", image: screen.image, sends: [
            "Idioma", "Español", "Notificaciones", "Activadas", "Ubicación", "Nunca", "Brillo"
        ], atRightEdge: ["Español", "Activadas", "Nunca"])
    }

    static var shop: ScreenCase {
        let screen = Screen(background: UIColor(red: 0.96, green: 0.96, blue: 0.94, alpha: 1))
        for (column, item) in [("긴팔 셔츠", "부드러운 면 소재"), ("겨울 모자", "따뜻한 양털 안감")].enumerated() {
            let x = 48 + CGFloat(column) * 570
            screen.card(CGRect(x: x, y: 100, width: 540, height: 640), .white)
            screen.card(CGRect(x: x + 30, y: 130, width: 480, height: 330), .systemTeal)
            screen.text(item.0, x: x + 36, y: 490, size: 48, bold: true)
            screen.text(item.1, x: x + 36, y: 560, size: 39, color: .darkGray)
            screen.text("₩39,000", x: x + 36, y: 640, size: 45, bold: true, color: .systemRed)
        }
        return ScreenCase(name: "shop", language: "ko", image: screen.image, sends: [
            "긴팔 셔츠", "부드러운 면 소재", "겨울 모자", "따뜻한 양털 안감"
        ])
    }

    static var thaiArticle: ScreenCase {
        let screen = Screen(background: .white)
        screen.text("ข่าววันนี้", x: 60, y: 90, size: 84, bold: true)
        screen.text("รถไฟสายใหม่เปิดให้บริการแล้วในเช้าวันนี้", x: 60, y: 230, size: 48)
        screen.text("ผู้โดยสารจำนวนมากรอขึ้นรถที่สถานีกลาง", x: 60, y: 302, size: 48)
        return ScreenCase(name: "thai", language: "th", image: screen.image, sends: [
            "ข่าววันนี้", "รถไฟสายใหม่เปิดให้บริการแล้วในเช้าวันนี้ผู้โดยสารจำนวนมากรอขึ้นรถที่สถานีกลาง"
        ])
    }

    /// White text on a busy picture once turned into a white block.
    static var picture: ScreenCase {
        let screen = Screen(background: .white)
        screen.noise(CGRect(x: 0, y: 0, width: 1206, height: 700))
        screen.text("Ofertas de verano", x: 90, y: 300, size: 90, bold: true, color: .white)
        return ScreenCase(
            name: "picture", language: "es", image: screen.image, sends: ["Ofertas de verano"], isReadable: false
        )
    }

    /// On the phone a page like this had Korean words split by line wraps,
    /// paragraphs drawn over the panel border and the speech bubble, and a
    /// caption that lost its centering.
    static var koreanComic: ScreenCase {
        let screen = Screen(background: .white)
        let story = "산책로는 강을 따라 천천히 이어지고 봄이 되면 길 양쪽으로 벚꽃이 피어난다. 주말에는 가족과 함께 걷는 사람들이 많다."
        screen.text("강가의 작은 산책로", x: 88, y: 60, size: 60)
        screen.outline(UIBezierPath(roundedRect: CGRect(x: 92, y: 170, width: 1022, height: 820), cornerRadius: 14))
        // The widest wrapping that splits two words.
        let lines = stride(from: CGFloat(940), to: 700, by: -5).lazy
            .map { Screen.wrap(story, width: $0, size: 48, splitsWords: true) }
            .first { $0.dropLast().filter { !story.contains($0 + " ") }.count >= 2 }!
        screen.paragraph(lines, x: 134, y: 215, size: 48)
        screen.card(CGRect(x: 300, y: 560, width: 240, height: 260), .brown)
        screen.outline(UIBezierPath(roundedRect: CGRect(x: 600, y: 500, width: 330, height: 100), cornerRadius: 50), width: 3)
        screen.text("언제 도착하나?", center: 765, y: 527, size: 38)
        screen.text("1971년 처음 공개", center: 603, y: 880, size: 48)
        return ScreenCase(name: "korean-comic", language: "ko", image: screen.image, sends: [
            "강가의 작은 산책로", story, "언제 도착하나?", "1971년 처음 공개"
        ], centered: ["언제 도착하나?", "1971년 처음 공개"])
    }

    /// On the phone the middle line of a paragraph like this, which is nearly
    /// all Latin, stayed in Korean and cut the sentence in three. Vision misreads
    /// it at one of these sizes and misses it at the other.
    static var koreanWithLatinLine: ScreenCase {
        let screen = Screen(background: .white)
        let middle = "SDK(Software Development Kit)를 통"
        let stories = [
            "공원 안내 화면은 다른 컴퓨터에서도 \(middle)해 누구나 쉽게 바꿀 수 있다.",
            "새로 나온 기능은 다른 컴퓨터에서도 \(middle)해 누구나 쉽게 사용할 수 있다."
        ]
        for (story, (size, y)) in zip(stories, [(CGFloat(40), CGFloat(120)), (54, 500)]) {
            let width = Screen.width(middle, size: size, bold: false) + 8
            screen.paragraph(
                Screen.wrap(story, width: width, size: size, splitsWords: true), x: 90, y: y, size: size
            )
        }
        return ScreenCase(name: "korean-latin-line", language: "ko", image: screen.image, sends: stories)
    }

    /// The same in Japanese, where Vision reads the end as "*17".
    static var japaneseWithLatinLine: ScreenCase {
        let screen = Screen(background: .white)
        screen.paragraph([
            "公園の案内は、ほかのパソコンでも", "SDK(Software Development Kit)を使", "って、だれでも簡単に変えられます。"
        ], x: 90, y: 120, size: 47)
        // Vision reads the brackets as wide ones.
        return ScreenCase(name: "japanese-latin-line", language: "ja", image: screen.image, sends: [
            "公園の案内は、ほかのパソコンでもSDK（Software Development Kit）を使って、だれでも簡単に変えられます。"
        ])
    }
}

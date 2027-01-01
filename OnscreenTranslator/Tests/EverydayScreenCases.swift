import UIKit

/// Everyday screens, and the kinds of text that people report other screen
/// translators getting wrong.
extension ScreenCase {
    static let everyday: [ScreenCase] = [
        receipt, socialPost, subtitles, russianMenu, chineseShop, arabicMessage, mixedLanguages, emoji, furigana, wrappedNumber
    ]

    /// Names and prices on one row are separate texts.
    static var receipt: ScreenCase {
        let screen = Screen(background: .white)
        screen.text("Panadería del Puerto", center: 603, y: 90, size: 60, bold: true)
        let rows = [("Café con leche", "2,50 €"), ("Tostada con tomate", "3,20 €"), ("Zumo de naranja", "2,90 €")]
        for (index, (name, price)) in rows.enumerated() {
            screen.text(name, x: 90, y: 240 + CGFloat(index) * 90, size: 45)
            screen.text(price, right: 1116, y: 240 + CGFloat(index) * 90, size: 45)
        }
        screen.text("Gracias por su visita", center: 603, y: 620, size: 45)
        return ScreenCase(name: "receipt", language: "es", image: screen.image, sends: [
            "Panadería del Puerto", "Café con leche", "Tostada con tomate", "Zumo de naranja", "Gracias por su visita"
        ], centered: ["Panadería del Puerto", "Gracias por su visita"])
    }

    /// The handle, the link and the time stay.
    static var socialPost: ScreenCase {
        let screen = Screen(background: .white)
        screen.text("@ana_lopez", x: 200, y: 90, size: 42, color: .systemGray)
        screen.text("Mañana abrimos la nueva tienda", x: 60, y: 200, size: 51)
        screen.text("del barrio, os esperamos a todos.", x: 60, y: 268, size: 51)
        screen.text("www.tienda.example/ofertas", x: 60, y: 400, size: 48, color: .systemBlue)
        screen.text("10:45", x: 60, y: 520, size: 39, color: .systemGray)
        return ScreenCase(name: "social-post", language: "es", image: screen.image, sends: [
            "Mañana abrimos la nueva tienda del barrio, os esperamos a todos."
        ])
    }

    static var subtitles: ScreenCase {
        let screen = Screen(background: .black)
        screen.noise(CGRect(x: 0, y: 300, width: 1206, height: 680))
        screen.text("No sabía que el tren", center: 603, y: 800, size: 57, bold: true, color: .white)
        screen.text("salía tan temprano.", center: 603, y: 874, size: 57, bold: true, color: .white)
        return ScreenCase(name: "subtitles", language: "es", image: screen.image, sends: [
            "No sabía que el tren salía tan temprano."
        ], isReadable: false)
    }

    static var russianMenu: ScreenCase {
        let screen = Screen(background: .white)
        let rows = ["Уведомления", "Конфиденциальность", "Язык и регион", "Выйти из аккаунта"]
        for (index, row) in rows.enumerated() { screen.text(row, x: 90, y: 120 + CGFloat(index) * 150, size: 51) }
        return ScreenCase(name: "russian-menu", language: "ru", image: screen.image, sends: rows)
    }

    static var chineseShop: ScreenCase {
        let screen = Screen(background: .white)
        screen.text("限时优惠活动", x: 60, y: 90, size: 72, bold: true)
        screen.text("今天下单的顾客可以免费领取一份小礼物，数量有限", x: 60, y: 230, size: 45)
        screen.text("送完为止。", x: 60, y: 296, size: 45)
        screen.text("¥128", x: 60, y: 420, size: 60, bold: true, color: .systemRed)
        screen.card(CGRect(x: 700, y: 560, width: 440, height: 130), .systemRed)
        screen.text("立即购买", center: 920, y: 597, size: 48, color: .white)
        return ScreenCase(name: "chinese-shop", language: "zh-Hans", image: screen.image, sends: [
            "限时优惠活动", "今天下单的顾客可以免费领取一份小礼物，数量有限送完为止。", "立即购买"
        ], centered: ["立即购买"])
    }

    /// Lines that start at the right weren't joined.
    static var arabicMessage: ScreenCase {
        let screen = Screen(background: .white)
        screen.text("تصل الحافلة إلى الساحة القديمة كل نصف ساعة", right: 1116, y: 120, size: 51)
        screen.text("حتى منتصف الليل", right: 1116, y: 192, size: 51)
        return ScreenCase(name: "arabic", language: "ar", image: screen.image, sends: [
            "تصل الحافلة إلى الساحة القديمة كل نصف ساعة حتى منتصف الليل"
        ])
    }

    /// What is already in English stays.
    static var mixedLanguages: ScreenCase {
        let screen = Screen(background: .white)
        screen.text("Your order has been shipped today", x: 60, y: 100, size: 51)
        screen.text("Tu pedido llegará el martes por la tarde", x: 60, y: 260, size: 51)
        return ScreenCase(name: "mixed-languages", language: "es", image: screen.image, sends: [
            "Tu pedido llegará el martes por la tarde"
        ])
    }

    /// Vision reads the emoji as letters, but the sentence stays in one piece.
    static var emoji: ScreenCase {
        let screen = Screen(background: .white)
        let text = "Feliz cumpleaños 🎉 que tengas un gran día"
        screen.text(text, x: 60, y: 100, size: 51)
        return ScreenCase(name: "emoji", language: "es", image: screen.image, sends: [text], misread: [text])
    }

    /// The small reading above the kanji isn't a text of its own.
    static var furigana: ScreenCase {
        let screen = Screen(background: .white)
        screen.text("としょかん", x: 76, y: 106, size: 29)
        screen.text("図書館は九時に開きます", x: 60, y: 130, size: 60)
        return ScreenCase(name: "furigana", language: "ja", image: screen.image, sends: ["図書館は九時に開きます"])
    }

    /// The year was taken for a price and left out of the sentence.
    static var wrappedNumber: ScreenCase {
        let screen = Screen(background: .white)
        screen.text("El puente viejo de la ciudad se terminó en", x: 60, y: 120, size: 51)
        screen.text("1897.", x: 60, y: 190, size: 51)
        return ScreenCase(name: "wrapped-number", language: "es", image: screen.image, sends: [
            "El puente viejo de la ciudad se terminó en 1897."
        ])
    }
}

import UIKit

/// What a user can send about a problem. The app never sends it by itself: it
/// fills in an email or a GitHub issue, and the user sends that.
struct ProblemReport: Identifiable {
    let id = UUID()
    /// e.g. "KO→EN", when the problem is about one translation.
    var languagePair: String?
    /// When that translation was made, for one that was saved earlier.
    var translatedOn: Date?
    /// The error or warning the app showed.
    var message: String?
    var original: UIImage?
    var translated: UIImage?

    var hasPictures: Bool { original != nil || translated != nil }

    /// Facts that help to find the problem. Shown to the user in full, and
    /// never includes text from the screenshot or the app it was taken in. In
    /// English, except for the message, because the developer reads it.
    func details(
        settings: AppSettings,
        version: String,
        system: String,
        model: String
    ) -> String {
        var lines = ["TapGloss: \(version)", "iOS: \(system)", "Model: \(model)", "App language: \(Locale.ofInterface.identifier)"]
        if let languagePair { lines.append("Languages: \(languagePair)") }
        lines.append("Translate into: \(settings.target)")
        lines.append("Translate from: \(Self.list(settings.sources))")
        lines.append("Never translate: \(Self.list(settings.understoodLanguages))")
        if let translatedOn {
            lines.append("Translated on: \(translatedOn.formatted(.iso8601.year().month().day()))")
        }
        if let message { lines.append("Message: \(message)") }
        return lines.joined(separator: "\n")
    }

    private static func list(_ codes: [String]) -> String {
        codes.isEmpty ? "not chosen" : codes.joined(separator: ", ")
    }

    /// The model's code, such as "iPhone18,3". iOS has no public name for it.
    static var deviceModel: String {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
            return "\(simulated) simulator"
        }
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

/// Links that open a filled-in report somewhere else.
enum ReportLink {
    /// GitHub refuses addresses of more than about 8,000 characters.
    private static let maxLength = 6000
    static let pasteNote = String(localized: "(Paste your description here. TapGloss copied it, because it was too long to fill in.)")

    /// The names are the field IDs in .github/ISSUE_TEMPLATE/problem.yml.
    /// `isCut` says that the description didn't fit and has to be pasted.
    static func gitHub(description: String, details: String) -> (url: URL, isCut: Bool) {
        let full = gitHubURL(description, details)
        if full.absoluteString.count <= maxLength { return (full, false) }
        return (gitHubURL(pasteNote, details), true)
    }

    private static func gitHubURL(_ description: String, _ details: String) -> URL {
        URL(string: "\(AppInfo.source.absoluteString)/issues/new?template=problem.yml"
            + "&description=\(encode(description))&details=\(encode(details))")!
    }

    static func emailBody(name: String, description: String, details: String) -> String {
        "\(description)\n\nName: \(name)\n\(details)"
    }

    static func email(to address: String, subject: String, body: String) -> URL? {
        URL(string: "mailto:\(address)?subject=\(encode(subject))&body=\(encode(body))")
    }

    /// Stricter than URLComponents, which leaves "+" alone. Websites read that
    /// as a space.
    private static func encode(_ text: String) -> String {
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: plain) ?? ""
    }
}

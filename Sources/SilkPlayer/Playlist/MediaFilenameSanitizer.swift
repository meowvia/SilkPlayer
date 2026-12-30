import Foundation

/// Sanitized media title representation containing extracted episode badge,
/// noise-stripped display title, and original title.
public struct SanitizedMediaTitle: Equatable, Sendable {
    /// Extracted episode badge, e.g. "E01", "S02E05", "第01集", or nil if none found.
    public let episodeBadge: String?
    /// Complete season and episode badge, prioritizing full "S01E03" format for top bar display.
    public let fullSeasonEpisodeBadge: String?
    /// Cleaned title without advertising noise or redundant encoding parameters.
    public let cleanTitle: String
    /// Compact display title intelligently optimized for drawer rows and sidebar lists.
    public let displayTitle: String
    /// Original raw title or filename.
    public let rawTitle: String

    public init(
        episodeBadge: String?,
        fullSeasonEpisodeBadge: String? = nil,
        cleanTitle: String,
        displayTitle: String? = nil,
        rawTitle: String
    ) {
        self.episodeBadge = episodeBadge
        self.fullSeasonEpisodeBadge = fullSeasonEpisodeBadge ?? episodeBadge
        self.cleanTitle = cleanTitle
        self.displayTitle = displayTitle ?? cleanTitle
        self.rawTitle = rawTitle
    }

    /// Complete header title including season/episode indicator and episode subtitle for prominent top bar display.
    public var headerTitle: String {
        let badge = fullSeasonEpisodeBadge ?? episodeBadge
        guard let b = badge, !b.isEmpty else {
            return displayTitle.isEmpty ? cleanTitle : displayTitle
        }
        let base = displayTitle.isEmpty ? cleanTitle : displayTitle
        if base.localizedCaseInsensitiveContains(b) {
            return base
        }
        if let dotRange = base.range(of: " · ") {
            let showPart = base[..<dotRange.lowerBound]
            let epPart = base[dotRange.upperBound...]
            return "\(showPart) · \(b) · \(epPart)"
        } else {
            return "\(base) · \(b)"
        }
    }
}

/// Four-tier media filename intelligent sanitization pipeline.
/// Designed for 120fps smooth scrolling performance (< 0.01ms per item).
public enum MediaFilenameSanitizer: Sendable {

    private static let adBracketsRegex: NSRegularExpression = {
        let pattern = #"[\[【\(\{][^\]】\)\}]{0,100}?(?:www|\b(?:com|net|cn|org|xyz|me|cc|tv|top)\b|电影|影视|字幕|发布|BT|dyg|人人|淘片|首发|阳光|电影港|高清|无水印|中字|双字|国语|粤语|dygangs?|5266ys)[^\]】\)\}]{0,100}?[\]】\)\}]"#
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    private static let standaloneDomainRegex: NSRegularExpression = {
        let pattern = #"(?i)\bwww\.[a-z0-9-]+\.[a-z]{2,4}\b"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let mediaTokensRegex: NSRegularExpression = {
        let pattern = #"(?i)(?:[\s._-]*\(www\.demolandia\.net\)|-thedigitaltheater\b|\b(4320p|2160p|1440p|1080p|1080i|720p|576p|480p|4k|8k|uhd|fhd|hd|remux|bluray|blu-ray|web[\s._-]?dl|webdl|webrip|hdtv|hdrip|bdrip|brrip|dvdrip|x265|x264|h\.?265|h\.?264|hevc|avc|av1|vp9|10bit|8bit|hdr10\+?|hdr|dovi|dv|dolby\s*vision|aac(?:\s*5\.1)?|ac3(?:\s*5\.1)?|e-?ac-?3|dd\+(?:\s*atmos|\s*5[\s.-]?1)?|ddp(?:\.?5[\s.-]?1)?|dts-hdma(?:\.?5[\s.-]?1)?|dts(?:-hd)?|truehd|atmos|mp3|flac|flv|mp4|mkv|avi|wmv|chs|cht|eng|aac5\.1|2audio|3audio|hybrid|nf|netflix|amzn|dsnp|mytvs|ddp?5[\s.-]?1|7[\s.-]?1|framestor)\b|(?:bd|hd)?(?:修正)?(?:国粤英三语|国英双语|国粤双语|国粤语|国语|粤语|中英双字|双语字幕|中文字幕|简繁中字|国语中字|粤语中字|韩语中字|日语中字|中字|双字|超清|高清|无水印)+)"#
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    /// Matches the start of a release/encoding tail so everything from the anchor to the end
    /// (including streaming source, audio channels, codecs, and `-ReleaseGroup` suffix) is truncated cleanly.
    private static let releaseTailRegex: NSRegularExpression = {
        let delimiter = #"[\s._\-\(\[]+"#
        let optionalYear = #"(?:(?:19[2-9]\d|20\d{2})[\s._-]+)?"#
        let optionalLang = #"(?:(?:korean|japanese|chinese|cantonese|mandarin|french|spanish|german|italian)[\s._-]+)?"#
        let techAnchor = #"(?:4320p|2160p|1440p|1080p|1080i|720p|576p|480p|4k|8k|uhd|fhd|1920x1080|3840x2160|(?:nf|netflix|amzn|amazon|dsnp|disney\+?|atvp|appletv\+?|hmax|max|hulu|pmtp|paramount\+?|pcok|peacock|mytvs|hq)[\s._-]+(?:web[\s._-]?dl|webdl|webrip|web|remux|bluray|blu-?ray|hdtv)|web[\s._-]?dl|webdl|webrip|remux|blu-?ray|bluray|bdrip|brrip|dvdrip|hdtv|hdrip|hdr10\+?|hdr|dovi|dolby[\s._-]?vision|h[\s._-]?265|h[\s._-]?264|x265|x264|hevc|avc|av1|vp9|10bit|8bit|dts[\s._-]?hd(?:ma)?|truehd|ddp[\s._-]?5[\s._-]?1|dd\+[\s._-]?atmos|dd\+[\s._-]?5[\s._-]?1|eac3|e-ac-3|ac3[\s._-]?5[\s._-]?1|aac5[\s._-]?1|2audio|3audio|(?:bd|hd)(?:修正)?(?:国粤英三语|国英双语|国粤双语|国粤语|中英双字|双语字幕|中文字幕|简繁中字|国语中字|粤语中字|韩语中字|日语中字|中字|双字))"#.replacingOccurrences(of: "\n", with: "")
        let chineseDirectTail = #"(?:(?:bd|hd)(?:修正)?(?:国粤英三语|国英双语|国粤双语|国粤语|中英双字|双语字幕|中文字幕|简繁中字|国语中字|粤语中字|韩语中字|日语中字|中字|双字)|国粤英三语|国英双语|国粤双语|国粤语|韩语中字|日语中字|粤语中字|国语中字|中英双字|简繁中字|双语字幕|中文字幕|无水印)+\s*$"#
        let pattern = #"(?i)(?:"# + delimiter + optionalYear + optionalLang + techAnchor + #"(?=$|[\s._\-\)\]]).*$|" + chineseDirectTail + #")"#
        return try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }()

    private static let trailingBareYearRegex: NSRegularExpression = {
        let pattern = #"[\s._-]+(?:19[2-9]\d|20\d{2})\s*$"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let bareYearOnlyRegex: NSRegularExpression = {
        let pattern = #"^(?:19[2-9]\d|20\d{2})$"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let seasonEpisodeRegex: NSRegularExpression = {
        let pattern = #"(?i)(?:^|[\s_.-])s(\d{1,2})e(\d{1,3})(?:[\s_.-]|$|[^\w])"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let episodeOnlyRegex: NSRegularExpression = {
        let pattern = #"(?i)(?:^|[\s_.-])(?:ep|e)(\d{1,3})(?:[\s_.-]|$|[^\w])"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let chineseEpisodeRegex: NSRegularExpression = {
        let pattern = #"第\s*(\d{1,3})\s*集"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let hyphenEpisodeRegex: NSRegularExpression = {
        let pattern = #"(?:^|\s+)-\s+(\d{1,3})\s+-"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let bracketEpisodeRegex: NSRegularExpression = {
        let pattern = #"[【\[](\d{1,3})[】\]]"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let episodeTokenStripRegex: NSRegularExpression = {
        let pattern = #"(?i)(?:^|[\s_.-])(?:s\d{1,2}e\d{1,3}|ep\d{1,3}|e\d{1,3}|第\s*\d{1,3}\s*集|[【\[]\d{1,3}[】\]])(?:[\s_.-]|$|[^\w])"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    /// Performs complete 4-tier sanitization on a raw title or filename.
    public static func sanitize(_ rawTitle: String) -> SanitizedMediaTitle {
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SanitizedMediaTitle(episodeBadge: nil, cleanTitle: "", rawTitle: rawTitle)
        }

        // Strip file extension if present
        let baseName: String
        let nsString = trimmed as NSString
        let ext = nsString.pathExtension
        if !ext.isEmpty && MediaFileClassifier.classify(url: URL(fileURLWithPath: trimmed)) != .unsupported {
            baseName = nsString.deletingPathExtension
        } else {
            baseName = trimmed
        }

        // L1: Extract episode badge
        let badges = extractEpisodeBadges(from: baseName)
        let episodeBadge = badges.badge
        let fullBadge = badges.fullBadge

        // L2: Clean noise (ads, websites, release tail, codec/resolution tokens)
        var cleaned: String
        if episodeBadge != nil,
           let epMatch = seasonEpisodeRegex.firstMatch(in: baseName, range: NSRange(location: 0, length: (baseName as NSString).length))
                ?? episodeOnlyRegex.firstMatch(in: baseName, range: NSRange(location: 0, length: (baseName as NSString).length))
                ?? chineseEpisodeRegex.firstMatch(in: baseName, range: NSRange(location: 0, length: (baseName as NSString).length)) {
            let nsBase = baseName as NSString
            let preRaw = nsBase.substring(to: epMatch.range.location)
            let postRaw = nsBase.substring(from: epMatch.range.location + epMatch.range.length)
            let cleanPre = stripTrailingBareYear(stripNoise(from: preRaw))
            let cleanPost = stripNoise(from: truncateReleaseTail(in: postRaw))
            cleaned = "\(cleanPre) \(cleanPost)"
        } else {
            cleaned = stripNoise(from: truncateReleaseTail(in: baseName))
        }

        // Strip episode token from clean title if badge was extracted and other text exists
        if episodeBadge != nil {
            let epRange = NSRange(location: 0, length: (cleaned as NSString).length)
            let withoutEp = episodeTokenStripRegex.stringByReplacingMatches(in: cleaned, range: epRange, withTemplate: " ")
            let nonSpace = withoutEp.trimmingCharacters(in: CharacterSet(charactersIn: " ._-_:;,./|"))
            if !nonSpace.isEmpty {
                cleaned = withoutEp
            }
        }

        // Replace dots and underscores with spaces if used as word separators
        cleaned = cleaned.replacingOccurrences(of: ".", with: " ")
        cleaned = cleaned.replacingOccurrences(of: "_", with: " ")

        // Collapse multiple spaces
        let components = cleaned.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        cleaned = components.joined(separator: " ")

        // Strip leading or trailing hyphens, colons, or punctuation
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: " -_:;,./|"))

        // Fallback: If clean title is empty or single punctuation, use baseName
        let finalTitle = cleaned.isEmpty ? baseName : cleaned
        let displayTitle = computeDisplayTitle(cleanTitle: finalTitle, episodeBadge: episodeBadge, baseName: baseName)

        return SanitizedMediaTitle(
            episodeBadge: episodeBadge,
            fullSeasonEpisodeBadge: fullBadge,
            cleanTitle: finalTitle,
            displayTitle: displayTitle,
            rawTitle: rawTitle
        )
    }

    /// Intelligently computes an optimized compact display title for series with episode subtitles,
    /// collapsing redundant bilingual translations so the episode name is never crowded out in narrow sidebars.
    private static func computeDisplayTitle(cleanTitle: String, episodeBadge: String?, baseName: String) -> String {
        guard let badge = episodeBadge, !badge.isEmpty else { return cleanTitle }

        let ns = baseName as NSString
        guard let match = seasonEpisodeRegex.firstMatch(in: baseName, range: NSRange(location: 0, length: ns.length)) ??
                          episodeOnlyRegex.firstMatch(in: baseName, range: NSRange(location: 0, length: ns.length)) ??
                          chineseEpisodeRegex.firstMatch(in: baseName, range: NSRange(location: 0, length: ns.length)) else {
            return cleanTitle
        }

        let preRaw = ns.substring(to: match.range.location)
        let postRaw = ns.substring(from: match.range.location + match.range.length)

        let noisePunctuation = CharacterSet(charactersIn: " -_:;,./|·•—~～[]【】()")

        // Clean noise from postRaw (truncate release tail first, then strip remaining codec/ad tokens)
        var cleanPost = adBracketsRegex.stringByReplacingMatches(in: postRaw, range: NSRange(location: 0, length: (postRaw as NSString).length), withTemplate: " ")
        cleanPost = standaloneDomainRegex.stringByReplacingMatches(in: cleanPost, range: NSRange(location: 0, length: (cleanPost as NSString).length), withTemplate: " ")
        cleanPost = truncateReleaseTail(in: cleanPost)
        cleanPost = mediaTokensRegex.stringByReplacingMatches(in: cleanPost, range: NSRange(location: 0, length: (cleanPost as NSString).length), withTemplate: " ")
        cleanPost = cleanPost.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")
        let postWords = cleanPost.components(separatedBy: .whitespacesAndNewlines).filter {
            !$0.trimmingCharacters(in: noisePunctuation).isEmpty
        }
        var epSubtitle = postWords.joined(separator: " ").trimmingCharacters(in: noisePunctuation)
        // Bare release year after SxxExx (e.g. Wednesday.S02E01.2022.2160p...) is not an episode title
        if bareYearOnlyRegex.firstMatch(in: epSubtitle, range: NSRange(location: 0, length: (epSubtitle as NSString).length)) != nil {
            epSubtitle = ""
        }

        // Clean preRaw (and strip trailing bare release year right before SxxExx)
        var cleanPre = adBracketsRegex.stringByReplacingMatches(in: preRaw, range: NSRange(location: 0, length: (preRaw as NSString).length), withTemplate: " ")
        cleanPre = stripTrailingBareYear(cleanPre)
        cleanPre = cleanPre.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")
        let preWords = cleanPre.components(separatedBy: .whitespacesAndNewlines).filter {
            !$0.trimmingCharacters(in: noisePunctuation).isEmpty
        }
        let preTitle = preWords.joined(separator: " ").trimmingCharacters(in: noisePunctuation)

        guard !epSubtitle.isEmpty else {
            return preTitle.isEmpty ? cleanTitle : (extractCompactShowTitle(from: preTitle, preWords: preWords) ?? cleanTitle)
        }

        if let compact = extractCompactShowTitle(from: preTitle, preWords: preWords), !compact.isEmpty {
            return "\(compact) · \(epSubtitle)"
        }
        return epSubtitle
    }

    private static func extractCompactShowTitle(from preTitle: String, preWords: [String]) -> String? {
        guard !preTitle.isEmpty else { return nil }
        let langCode = UserDefaults.standard.string(forKey: "appLanguage") ?? Locale.current.language.languageCode?.identifier
        let isEnglishPreferred = (langCode == "en")

        if isEnglishPreferred {
            let enTokens = preWords.filter { word in
                !word.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
            }
            let enTitle = enTokens.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " -_:;,./|"))
            if !enTitle.isEmpty {
                return enTitle
            }
        }

        let hasChinese = preTitle.unicodeScalars.contains { $0.value >= 0x4E00 && $0.value <= 0x9FFF }
        if hasChinese {
            var cnChars = ""
            for char in preTitle {
                if ("\u{4e00}"..."\u{9fa5}").contains(char) || ("0"..."9").contains(char) {
                    cnChars.append(char)
                } else if !cnChars.isEmpty {
                    break
                }
            }
            if !cnChars.isEmpty {
                return cnChars
            }
        }

        return preTitle
    }

    /// Truncates from the first strong release/encoding tail anchor to the end,
    /// only when a meaningful non-punctuation title prefix exists before the match.
    private static func truncateReleaseTail(in text: String) -> String {
        let ns = text as NSString
        guard ns.length > 0 else { return text }
        let fullRange = NSRange(location: 0, length: ns.length)
        guard let match = releaseTailRegex.firstMatch(in: text, range: fullRange) else {
            return text
        }
        let prefix = ns.substring(to: match.range.location)
        let meaningful = prefix.trimmingCharacters(in: CharacterSet(charactersIn: " ._-:;,./|·•—~～[]【】()"))
        guard !meaningful.isEmpty else {
            return text
        }
        return prefix
    }

    private static func stripTrailingBareYear(_ text: String) -> String {
        let ns = text as NSString
        let trimmedRight = text.replacingOccurrences(of: #"[\s._-]+$"#, with: "", options: .regularExpression)
        let nsTrimmed = trimmedRight as NSString
        guard let match = trailingBareYearRegex.firstMatch(in: trimmedRight, range: NSRange(location: 0, length: nsTrimmed.length)) else {
            return text
        }
        let prefix = nsTrimmed.substring(to: match.range.location)
        let meaningful = prefix.trimmingCharacters(in: CharacterSet(charactersIn: " ._-:;,./|·•—~～[]【】()"))
        guard !meaningful.isEmpty else {
            return text
        }
        _ = ns
        return prefix
    }

    // MARK: - Level 1: Episode Badge Extraction
    private static func extractEpisodeBadges(from text: String) -> (badge: String?, fullBadge: String?) {
        let nsRange = NSRange(location: 0, length: (text as NSString).length)

        // SxxExx pattern
        if let match = seasonEpisodeRegex.firstMatch(in: text, range: nsRange) {
            let seasonStr = (text as NSString).substring(with: match.range(at: 1))
            let epStr = (text as NSString).substring(with: match.range(at: 2))
            if let season = Int(seasonStr), let ep = Int(epStr) {
                let full = String(format: "S%02dE%02d", season, ep)
                let compact = season == 1 ? String(format: "E%02d", ep) : full
                return (compact, full)
            }
        }

        // Chinese 第xx集 pattern
        if let match = chineseEpisodeRegex.firstMatch(in: text, range: nsRange) {
            let epStr = (text as NSString).substring(with: match.range(at: 1))
            if let ep = Int(epStr) {
                let b = String(format: "第%02d集", ep)
                return (b, b)
            }
        }

        // EPxx or Exx pattern
        if let match = episodeOnlyRegex.firstMatch(in: text, range: nsRange) {
            let epStr = (text as NSString).substring(with: match.range(at: 1))
            if let ep = Int(epStr) {
                let b = String(format: "E%02d", ep)
                return (b, b)
            }
        }

        // Chinese bracket 【01】 pattern
        if let match = bracketEpisodeRegex.firstMatch(in: text, range: nsRange) {
            let epStr = (text as NSString).substring(with: match.range(at: 1))
            if let ep = Int(epStr) {
                let b = String(format: "E%02d", ep)
                return (b, b)
            }
        }

        // Hyphen separated episode number: " - 01 -"
        if let match = hyphenEpisodeRegex.firstMatch(in: text, range: nsRange) {
            let epStr = (text as NSString).substring(with: match.range(at: 1))
            if let ep = Int(epStr) {
                let b = String(format: "E%02d", ep)
                return (b, b)
            }
        }

        return (nil, nil)
    }

    // MARK: - Level 2: Noise Stripping
    private static func stripNoise(from text: String) -> String {
        var str = text

        // Strip bracketed advertising tags
        let adRange = NSRange(location: 0, length: (str as NSString).length)
        str = adBracketsRegex.stringByReplacingMatches(in: str, range: adRange, withTemplate: "")

        // Strip standalone domains
        let domainRange = NSRange(location: 0, length: (str as NSString).length)
        str = standaloneDomainRegex.stringByReplacingMatches(in: str, range: domainRange, withTemplate: "")

        // Strip codec, resolution, and quality tokens
        let mediaRange = NSRange(location: 0, length: (str as NSString).length)
        str = mediaTokensRegex.stringByReplacingMatches(in: str, range: mediaRange, withTemplate: "")

        return str
    }

    // MARK: - Level 5: Semantic Natural Batch Sorting & Series Association
    public struct EpisodeInfo: Equatable, Sendable {
        public let season: Int?
        public let episode: Int?

        public init(season: Int?, episode: Int?) {
            self.season = season
            self.episode = episode
        }
    }

    /// Normalized series identity and episode coordinates extracted from a video filename.
    public struct SeriesEpisodeSignature: Equatable, Sendable {
        public let seriesKey: String
        public let season: Int?
        public let episode: Int
        public let isExplicitMarker: Bool

        public init(seriesKey: String, season: Int?, episode: Int, isExplicitMarker: Bool) {
            self.seriesKey = seriesKey
            self.season = season
            self.episode = episode
            self.isExplicitMarker = isExplicitMarker
        }
    }

    private static let explicitSeasonEpisodeRegex: NSRegularExpression = {
        let pattern = #"(?i)(?:^|[\s._\-\[\(【]|(?<=[\u4e00-\u9fff]))s(\d{1,2})[._\s-]?e(\d{1,3})(?=[\s._\-\]\)】vV]|$|[^\da-zA-Z])"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let explicitEpisodeKeywordRegex: NSRegularExpression = {
        let pattern = #"(?i)(?:^|[\s._\-\[\(【]|(?<=[\u4e00-\u9fff]))(?:episode|ep|e)[._\s]?(\d{1,3})(?=[\s._\-\]\)】vV]|$|[^\da-zA-Z])"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let explicitChineseEpisodeRegex: NSRegularExpression = {
        let pattern = #"第\s*(\d{1,3})\s*[集话話期]"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let explicitHyphenEpisodeRegex: NSRegularExpression = {
        let pattern = #"(?:^|\s+)-\s+(\d{1,3})(?=\s+(?:-|\[|\(|【)|$)"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let screenRecordingKeywordRegex: NSRegularExpression = {
        let pattern = #"(?i)(?:\bscreen\s*recording\b|\bscreen\s*capture\b|\bscreenshot\b|屏幕录制|屏幕录像|录屏|截屏)"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let dateOrTimestampRegex: NSRegularExpression = {
        let pattern = #"(?:(?:19|20)\d{2}[-_./](?:0?[1-9]|1[0-2])[-_./](?:0?[1-9]|[12]\d|3[01])|(?:0?[1-9]|[12]\d|3[01])[-_./](?:0?[1-9]|1[0-2])[-_./](?:19|20)\d{2}|(?:^|[^\d])(?:[01]\d|2[0-3])[._-][0-5]\d[._-][0-5]\d(?:[^\d]|$)|(?:^|[^\d])(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])(?:[^\d]|$))"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let cameraPrefixRegex: NSRegularExpression = {
        let pattern = #"(?i)^(?:IMG|VID|MOV|DSC|DCIM|PXL|DJI|GOPR|MVI|C\d{4})[_-]"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static let trailingSeriesNumberRegex: NSRegularExpression = {
        let pattern = #"(?i)^(.+?)(?:(?:[\s._\-]+(?:part|pt|vol|disc|cd)[._\s-]*)|[\s._\-]+|(?<=[\u4e00-\u9fff]))(\d{1,3})$"#
        return try! NSRegularExpression(pattern: pattern)
    }()

    private static func cleanSeriesTitleFragment(_ text: String) -> String {
        var cleaned = stripNoise(from: text)
        cleaned = cleaned.replacingOccurrences(of: ".", with: " ")
        cleaned = cleaned.replacingOccurrences(of: "_", with: " ")
        let words = cleaned.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        cleaned = words.joined(separator: " ")
        cleaned = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: " -_:;,./|·•—~～[]【】()"))
        return cleaned.lowercased()
    }

    /// Extracts normalized series title key and episode numbers from a filename or path,
    /// rejecting screen-recording timestamps, date codes, and generic camera filenames.
    public static func extractSeriesEpisodeSignature(from fileNameOrPath: String) -> SeriesEpisodeSignature? {
        let lastComponent = URL(fileURLWithPath: fileNameOrPath).lastPathComponent
        let nsComponent = lastComponent as NSString
        let ext = nsComponent.pathExtension
        let baseName: String
        if !ext.isEmpty && MediaFileClassifier.classify(url: URL(fileURLWithPath: lastComponent)) != .unsupported {
            baseName = nsComponent.deletingPathExtension
        } else {
            baseName = lastComponent
        }

        let trimmed = baseName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let ns = trimmed as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        func makeExplicitSignature(matchRange: NSRange, season: Int?, episode: Int) -> SeriesEpisodeSignature {
            let preRaw = ns.substring(to: matchRange.location)
            let postRaw = ns.substring(from: matchRange.location + matchRange.length)
            let preKey = cleanSeriesTitleFragment(preRaw)
            let seriesKey = preKey.isEmpty ? cleanSeriesTitleFragment(postRaw) : preKey
            return SeriesEpisodeSignature(seriesKey: seriesKey, season: season, episode: episode, isExplicitMarker: true)
        }

        // Tier 1: Explicit season/episode markers
        if let match = explicitSeasonEpisodeRegex.firstMatch(in: trimmed, range: fullRange),
           let season = Int(ns.substring(with: match.range(at: 1))),
           let ep = Int(ns.substring(with: match.range(at: 2))) {
            return makeExplicitSignature(matchRange: match.range, season: season, episode: ep)
        }

        if let match = explicitChineseEpisodeRegex.firstMatch(in: trimmed, range: fullRange),
           let ep = Int(ns.substring(with: match.range(at: 1))) {
            return makeExplicitSignature(matchRange: match.range, season: nil, episode: ep)
        }

        if let match = explicitEpisodeKeywordRegex.firstMatch(in: trimmed, range: fullRange),
           let ep = Int(ns.substring(with: match.range(at: 1))) {
            return makeExplicitSignature(matchRange: match.range, season: nil, episode: ep)
        }

        if let match = bracketEpisodeRegex.firstMatch(in: trimmed, range: fullRange),
           let ep = Int(ns.substring(with: match.range(at: 1))),
           ![264, 265, 480, 720].contains(ep) {
            return makeExplicitSignature(matchRange: match.range, season: nil, episode: ep)
        }

        if let match = explicitHyphenEpisodeRegex.firstMatch(in: trimmed, range: fullRange),
           let ep = Int(ns.substring(with: match.range(at: 1))) {
            return makeExplicitSignature(matchRange: match.range, season: nil, episode: ep)
        }

        // Tier 2: Series sequential numbering (exclude dates, timestamps, screen recordings, camera dumps)
        if screenRecordingKeywordRegex.firstMatch(in: trimmed, range: fullRange) != nil
            || dateOrTimestampRegex.firstMatch(in: trimmed, range: fullRange) != nil
            || cameraPrefixRegex.firstMatch(in: trimmed, range: fullRange) != nil {
            return nil
        }

        let noiseStripped = stripNoise(from: trimmed)
            .trimmingCharacters(in: CharacterSet(charactersIn: " -_:;,./|·•—~～"))
        guard !noiseStripped.isEmpty else { return nil }

        let nsStripped = noiseStripped as NSString
        let strippedRange = NSRange(location: 0, length: nsStripped.length)
        if let match = trailingSeriesNumberRegex.firstMatch(in: noiseStripped, range: strippedRange),
           let ep = Int(nsStripped.substring(with: match.range(at: 2))) {
            let prefixRaw = nsStripped.substring(with: match.range(at: 1))
            let seriesKey = cleanSeriesTitleFragment(prefixRaw)
            guard !seriesKey.isEmpty else { return nil }
            return SeriesEpisodeSignature(seriesKey: seriesKey, season: nil, episode: ep, isExplicitMarker: false)
        }

        return nil
    }

    /// Extracts integer season and episode indices for semantic numerical comparison.
    public static func extractSeasonAndEpisode(from text: String) -> EpisodeInfo {
        let nsRange = NSRange(location: 0, length: (text as NSString).length)

        // SxxExx pattern
        if let match = seasonEpisodeRegex.firstMatch(in: text, range: nsRange) {
            let seasonStr = (text as NSString).substring(with: match.range(at: 1))
            let epStr = (text as NSString).substring(with: match.range(at: 2))
            if let season = Int(seasonStr), let ep = Int(epStr) {
                return EpisodeInfo(season: season, episode: ep)
            }
        }

        // Chinese 第xx集 pattern
        if let match = chineseEpisodeRegex.firstMatch(in: text, range: nsRange) {
            let epStr = (text as NSString).substring(with: match.range(at: 1))
            if let ep = Int(epStr) {
                return EpisodeInfo(season: 1, episode: ep)
            }
        }

        // EPxx or Exx pattern
        if let match = episodeOnlyRegex.firstMatch(in: text, range: nsRange) {
            let epStr = (text as NSString).substring(with: match.range(at: 1))
            if let ep = Int(epStr) {
                return EpisodeInfo(season: 1, episode: ep)
            }
        }

        // Chinese bracket 【01】 pattern
        if let match = bracketEpisodeRegex.firstMatch(in: text, range: nsRange) {
            let epStr = (text as NSString).substring(with: match.range(at: 1))
            if let ep = Int(epStr) {
                return EpisodeInfo(season: 1, episode: ep)
            }
        }

        // Hyphen separated episode number: " - 01 -"
        if let match = hyphenEpisodeRegex.firstMatch(in: text, range: nsRange) {
            let epStr = (text as NSString).substring(with: match.range(at: 1))
            if let ep = Int(epStr) {
                return EpisodeInfo(season: 1, episode: ep)
            }
        }

        return EpisodeInfo(season: nil, episode: nil)
    }

    /// Extracts series prefix excluding episode identifiers to prevent cross-series interleaving.
    public static func extractSeriesPrefix(from text: String) -> String {
        let ns = text as NSString
        let ext = ns.pathExtension
        let baseName = ext.isEmpty ? text : ns.deletingPathExtension
        let epRange = NSRange(location: 0, length: (baseName as NSString).length)
        let stripped = episodeTokenStripRegex.stringByReplacingMatches(in: baseName, range: epRange, withTemplate: " ")
        return stripped.trimmingCharacters(in: CharacterSet(charactersIn: " ._-_:;,./|"))
    }

    /// Compares two media paths with intelligent semantic episode priority and Apple localized standard ordering.
    public static func compareNaturalOrder(path1: String, path2: String) -> Bool {
        let file1 = URL(fileURLWithPath: path1).lastPathComponent
        let file2 = URL(fileURLWithPath: path2).lastPathComponent

        if let sig1 = extractSeriesEpisodeSignature(from: file1),
           let sig2 = extractSeriesEpisodeSignature(from: file2) {
            if sig1.seriesKey != sig2.seriesKey {
                let keyComp = sig1.seriesKey.localizedStandardCompare(sig2.seriesKey)
                if keyComp != .orderedSame {
                    return keyComp == .orderedAscending
                }
            }
            let s1 = sig1.season ?? 1
            let s2 = sig2.season ?? 1
            if s1 != s2 {
                return s1 < s2
            }
            if sig1.episode != sig2.episode {
                return sig1.episode < sig2.episode
            }
            return file1.localizedStandardCompare(file2) == .orderedAscending
        }

        let prefix1 = extractSeriesPrefix(from: file1)
        let prefix2 = extractSeriesPrefix(from: file2)

        // If both files have distinct non-empty series titles, group by series title first
        if !prefix1.isEmpty && !prefix2.isEmpty && prefix1 != prefix2 {
            let prefixComp = prefix1.localizedStandardCompare(prefix2)
            if prefixComp != .orderedSame {
                return prefixComp == .orderedAscending
            }
        }

        // Within the same series (or generic episode names), compare by season and episode number
        let epInfo1 = extractSeasonAndEpisode(from: file1)
        let epInfo2 = extractSeasonAndEpisode(from: file2)

        if let ep1 = epInfo1.episode, let ep2 = epInfo2.episode {
            let s1 = epInfo1.season ?? 1
            let s2 = epInfo2.season ?? 1
            if s1 != s2 {
                return s1 < s2
            }
            if ep1 != ep2 {
                return ep1 < ep2
            }
        }

        // Fallback to Apple native Finder localizedStandardCompare
        return file1.localizedStandardCompare(file2) == .orderedAscending
    }
}

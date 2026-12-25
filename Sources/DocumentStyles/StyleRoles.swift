// Adapted from Swift-DocStudio with generic examples and terminology.
import Foundation

/// A part of a document that a theme styles, such as the body text or a
/// heading. Roles are presentation semantics, not Markdown elements, CSS
/// selectors or Typst functions: each projector maps them to its own target.
///
/// The raw values match the role IDs of existing themes, so their JSON reads
/// unchanged.
public enum DocumentStyleRole: String, CaseIterable, Codable, Sendable, Identifiable {
    case paper = "document.paper"
    case body = "body"
    case h1 = "heading.1"
    case h2 = "heading.2"
    case h3 = "heading.3"
    case h4 = "heading.4"
    case h5 = "heading.5"
    case h6 = "heading.6"
    case link = "link"
    case quote = "blockquote"
    case code = "code-block"
    case tableHeader = "table.header-cell"
    case paragraph = "paragraph"
    case strong = "strong"
    case emphasis = "emphasis"
    case unorderedList = "list.unordered"
    case orderedList = "list.ordered"
    case listItem = "list.item"
    case unorderedMarker = "list.marker.unordered"
    case orderedMarker = "list.marker.ordered"

    // Format 4: the roles of the semantic profile v2 that SwiftUI-MD uses,
    // so every view styles the same parts with the same IDs.
    case strikethrough = "strikethrough"
    case inlineCode = "inline-code"
    case thematicBreak = "thematic-break"
    case taskListItem = "list.task-item"
    case checkedMarker = "list.marker.checked"
    case uncheckedMarker = "list.marker.unchecked"
    case table = "table"
    case tableHeaderRow = "table.header-row"
    case tableBodyRow = "table.body-row"
    case tableBodyCell = "table.body-cell"
    case image = "image"
    case figureCaption = "figure.caption"
    case inlineMath = "math.inline"
    case displayMath = "math.display"
    case diagram = "diagram"
    case footnote = "footnote"
    case footnoteReference = "footnote.reference"
    case rendererDiagnostic = "renderer-diagnostic"
    case unsupportedContent = "unsupported-content-placeholder"
    case alertNote = "alert.note"
    case alertTip = "alert.tip"
    case alertImportant = "alert.important"
    case alertWarning = "alert.warning"
    case alertCaution = "alert.caution"

    // Format 5: what a page style puts around the text of a paged document.
    // The page style decides where they stand and what they say.
    case pageHeader = "page.header"
    case pageFooter = "page.footer"
    case pageNumber = "page.number"
    case pageWatermark = "page.watermark"
    // The parts of a diagram (format 6). What a part doesn't set follows the
    // role `diagram`. The names after the dot are those of `DiagramPart` in
    // Swift-DiagramKit.
    case diagramNode = "diagram.node"
    case diagramEdge = "diagram.edge"
    case diagramEdgeLabel = "diagram.edge-label"
    case diagramGroup = "diagram.group"
    case diagramNote = "diagram.note"
    case diagramTitle = "diagram.title"
    case diagramAxis = "diagram.axis"
    case diagramLegend = "diagram.legend"
    // The words of a code block (format 7). What a role doesn't set follows
    // the role `code-block`. Without any of them code has one color.
    case codeKeyword = "code.keyword"
    case codeString = "code.string"
    case codeNumber = "code.number"
    case codeComment = "code.comment"
    case codeName = "code.name"
    // The title block and the table of contents (format 8). What the theme
    // doesn't set follows the first headings and the text. The entry comes
    // before the chapter, which follows it.
    case documentTitle = "document.title"
    case documentSubtitle = "document.subtitle"
    case documentByline = "document.byline"
    case contentsTitle = "contents.title"
    case contentsEntry = "contents.entry"
    case contentsChapter = "contents.chapter"

    public var id: String { rawValue }

    /// The English name of the role.
    public var title: String {
        switch self {
        case .paper: "Document Paper"
        case .body: "Base Typography"
        case .h1: "Heading 1"
        case .h2: "Heading 2"
        case .h3: "Heading 3"
        case .h4: "Heading 4"
        case .h5: "Heading 5"
        case .h6: "Heading 6"
        case .link: "Link"
        case .quote: "Blockquote"
        case .code: "Code Block"
        case .tableHeader: "Table Header Cell"
        case .paragraph: "Paragraph"
        case .strong: "Strong"
        case .emphasis: "Emphasis"
        case .unorderedList: "Unordered List"
        case .orderedList: "Ordered List"
        case .listItem: "List Item"
        case .unorderedMarker: "Unordered List Marker"
        case .orderedMarker: "Ordered List Marker"
        case .strikethrough: "Strikethrough"
        case .inlineCode: "Inline Code"
        case .thematicBreak: "Thematic Break"
        case .taskListItem: "Task List Item"
        case .checkedMarker: "Checked Task Marker"
        case .uncheckedMarker: "Unchecked Task Marker"
        case .table: "Table"
        case .tableHeaderRow: "Table Header Row"
        case .tableBodyRow: "Table Body Row"
        case .tableBodyCell: "Table Body Cell"
        case .image: "Image"
        case .figureCaption: "Figure Caption"
        case .inlineMath: "Inline Math"
        case .displayMath: "Display Math"
        case .diagram: "Diagram"
        case .footnote: "Footnote"
        case .footnoteReference: "Footnote Reference"
        case .rendererDiagnostic: "Renderer Diagnostic"
        case .unsupportedContent: "Unsupported Content"
        case .alertNote: "Note Alert"
        case .alertTip: "Tip Alert"
        case .alertImportant: "Important Alert"
        case .alertWarning: "Warning Alert"
        case .alertCaution: "Caution Alert"
        case .pageHeader: "Page Header"
        case .pageFooter: "Page Footer"
        case .pageNumber: "Page Number"
        case .pageWatermark: "Page Watermark"
        case .diagramNode: "Diagram Node"
        case .diagramEdge: "Diagram Edge"
        case .diagramEdgeLabel: "Diagram Edge Label"
        case .diagramGroup: "Diagram Group"
        case .diagramNote: "Diagram Note"
        case .diagramTitle: "Diagram Title"
        case .diagramAxis: "Diagram Axis"
        case .diagramLegend: "Diagram Legend"
        case .codeKeyword: "Code Keyword"
        case .codeString: "Code String"
        case .codeNumber: "Code Number"
        case .codeComment: "Code Comment"
        case .codeName: "Code Name"
        case .documentTitle: "Document Title"
        case .documentSubtitle: "Document Subtitle"
        case .documentByline: "Document Byline"
        case .contentsTitle: "Contents Title"
        case .contentsEntry: "Contents Entry"
        case .contentsChapter: "Contents Chapter"
        }
    }

    /// Roles that came with format version 4.
    public var requiresFormat4: Bool {
        Self.allCases.firstIndex(of: self)! >= Self.allCases.firstIndex(of: .strikethrough)!
    }

    /// Roles that came with format version 5.
    public var requiresFormat5: Bool { isPageFurniture }

    /// Roles that came with format version 6.
    public var requiresFormat6: Bool { isDiagramPart }

    /// Roles that came with format version 7.
    public var requiresFormat7: Bool { isCodeToken }

    /// Roles that came with format version 8.
    public var requiresFormat8: Bool { isTitleBlock || isContents }

    /// Whether the role is a line of the title block: title, subtitle or byline.
    public var isTitleBlock: Bool {
        self == .documentTitle || self == .documentSubtitle || self == .documentByline
    }

    /// Whether the role is a part of the table of contents.
    public var isContents: Bool { rawValue.hasPrefix("contents.") }

    /// Whether the role is a kind of word in a code block, such as a keyword
    /// or a comment. What finds the words is the program that writes the
    /// document, or Typst itself.
    public var isCodeToken: Bool { rawValue.hasPrefix("code.") }

    /// The kind of word: `keyword`, `string`, `number`, `comment` or `name`.
    public var codeToken: String? { isCodeToken ? String(rawValue.dropFirst("code.".count)) : nil }

    /// Whether the role is a part of a diagram, such as a node or a note. The
    /// engine that draws the diagram applies it; text around it never does.
    public var isDiagramPart: Bool { rawValue.hasPrefix("diagram.") }

    /// The part of a diagram, as Swift-DiagramKit names it: `node`, `edge-label`, …
    public var diagramPart: String? { isDiagramPart ? String(rawValue.dropFirst("diagram.".count)) : nil }

    /// Whether the role stands around the text of a page, not in it: header,
    /// footer, page number and watermark. A ``PageStyle`` places them; views
    /// without pages don't show them.
    public var isPageFurniture: Bool { rawValue.hasPrefix("page.") }

    /// Rich content that stands as a block of its own: display math,
    /// diagrams and images. Engines draw it; the theme places and colors it.
    public var isFigure: Bool { self == .displayMath || self == .diagram || self == .image }

    /// Roles that came with format version 3.
    public var requiresFormat3: Bool {
        switch self {
        case .paragraph, .strong, .emphasis, .unorderedList, .orderedList, .listItem, .unorderedMarker,
            .orderedMarker:
            true
        default: requiresFormat4
        }
    }

    /// The oldest format version that has the role.
    public var formatVersion: Int {
        requiresFormat8
            ? 8
            : requiresFormat7
                ? 7
                : requiresFormat6 ? 6 : requiresFormat5 ? 5 : requiresFormat4 ? 4 : requiresFormat3 ? 3 : 1
    }

    /// Whether the role can have a background.
    public var permitsSurface: Bool {
        switch self {
        case .quote, .code, .tableHeader, .inlineCode, .checkedMarker, .uncheckedMarker, .table, .tableHeaderRow,
            .tableBodyRow, .tableBodyCell,
            .image, .displayMath, .diagram, .rendererDiagnostic, .unsupportedContent,
            .alertNote, .alertTip, .alertImportant, .alertWarning, .alertCaution,
            .diagramNode, .diagramEdgeLabel, .diagramGroup, .diagramNote, .diagramLegend:
            true
        default: false
        }
    }
    /// Whether the role is a box that can have padding, borders and rounded corners: quotes, code,
    /// alerts, figures and placeholders. Table cells only permit padding, parts of diagrams only a line
    /// and corners.
    public var permitsBox: Bool {
        switch self {
        case .quote, .code, .inlineCode, .image, .displayMath, .diagram, .rendererDiagnostic, .unsupportedContent,
            .alertNote, .alertTip, .alertImportant, .alertWarning, .alertCaution:
            true
        default: false
        }
    }
    /// Whether the role is a heading.
    public var isHeading: Bool { headingLevel != nil }
    /// Whether the role is a GitHub alert (note, tip, important, warning,
    /// caution). Its foreground colors the bar and the title.
    public var isAlert: Bool { rawValue.hasPrefix("alert.") }
    /// The kind of an alert, as Markdown writes it: `note`, `tip`, …
    public var alertKind: String? { isAlert ? String(rawValue.dropFirst("alert.".count)) : nil }
    /// Whether the role is a list marker.
    public var isMarker: Bool { self == .unorderedMarker || self == .orderedMarker }
    /// Whether the role is the marker of a task item.
    public var isTaskMarker: Bool { self == .checkedMarker || self == .uncheckedMarker }
    /// Whether the role is a list.
    public var isList: Bool { self == .unorderedList || self == .orderedList }

    /// The level of a heading role, 1 to 6.
    public var headingLevel: Int? {
        switch self {
        case .h1: 1
        case .h2: 2
        case .h3: 3
        case .h4: 4
        case .h5: 5
        case .h6: 6
        default: nil
        }
    }

    /// The properties a theme may set for the role.
    public var properties: Set<DocumentStyleProperty> {
        var result = contentProperties
        if permitsBox { result.formUnion([.padding, .border, .radius]) }
        if self == .tableHeader || self == .tableBodyCell { result.insert(.padding) }
        return result
    }

    /// The properties of the role without those of its box.
    private var contentProperties: Set<DocumentStyleProperty> {
        if self == .paper { return [.foreground] }
        if isList { return [.indent, .before, .after, .markerPosition] }
        if isMarker { return [.font, .foreground, .size, .weight, .markerKind] }
        switch self {
        case .strikethrough: return [.foreground, .decoration]
        case .thematicBreak: return [.foreground, .before, .after]
        case .taskListItem: return [.font, .foreground, .size, .weight, .slant, .alignment, .leading, .itemSpacing]
        // The foreground draws the check, the surface fills the box.
        case .checkedMarker, .uncheckedMarker: return [.foreground, .size, .surface]
        // A table's foreground is the color of its rules.
        case .table: return [.foreground, .surface, .before, .after]
        case .tableHeaderRow, .tableBodyRow: return [.surface]
        case .tableBodyCell: return [.font, .foreground, .size, .weight, .slant, .alignment, .surface]
        case .image: return [.surface, .alignment, .measure, .before, .after]
        case .displayMath: return [.font, .foreground, .size, .surface, .alignment, .before, .after]
        // A diagram's font and foreground are those of its labels; the
        // palette colors its data series.
        case .diagram:
            return [.font, .foreground, .size, .surface, .alignment, .measure, .before, .after, .palette]
        case .inlineMath: return [.font, .foreground, .size]
        case .inlineCode: return [.font, .foreground, .size, .weight, .surface]
        case .figureCaption: return [.font, .foreground, .size, .weight, .slant, .alignment, .before, .after]
        case .footnote: return [.font, .foreground, .size, .leading, .before, .after]
        case .footnoteReference: return [.foreground, .size, .weight]
        case .rendererDiagnostic, .unsupportedContent: return [.font, .foreground, .size, .surface]
        case .alertNote, .alertTip, .alertImportant, .alertWarning, .alertCaution:
            return [.font, .foreground, .size, .surface, .before, .after]
        case .pageHeader, .pageFooter, .pageNumber, .pageWatermark, .diagramTitle:
            return [.font, .foreground, .size, .weight, .slant]
        // A part has one line: the border of a shape, or the edge or axis itself.
        case .diagramNode, .diagramGroup, .diagramNote, .diagramLegend:
            return [.font, .foreground, .size, .weight, .slant, .surface, .border, .radius]
        case .diagramEdge: return [.border]
        case .diagramEdgeLabel: return [.font, .foreground, .size, .weight, .slant, .surface]
        case .diagramAxis: return [.font, .foreground, .size, .weight, .slant, .border]
        // Another font or size would move the columns of the code.
        case .codeKeyword, .codeString, .codeNumber, .codeComment, .codeName: return [.foreground, .weight, .slant]
        case .documentTitle, .documentSubtitle, .documentByline, .contentsTitle:
            return [.font, .foreground, .size, .weight, .slant, .alignment, .leading, .before, .after]
        case .contentsChapter: return [.font, .foreground, .size, .weight, .slant, .leading, .before, .after]
        // The indent is that of each level below the first.
        case .contentsEntry: return [.font, .foreground, .size, .weight, .slant, .leading, .before, .after, .indent]
        default: break
        }
        var result: Set<DocumentStyleProperty> = [.font, .foreground, .size, .weight, .slant]
        if self == .body { result.formUnion([.leading, .measure]) }
        if self == .paragraph { result.formUnion([.alignment, .firstLineIndent, .before, .after, .leading]) }
        if isHeading || self == .quote { result.formUnion([.before, .after, .leading]) }
        if self == .listItem { result.formUnion([.alignment, .leading, .itemSpacing]) }
        if [.strong, .emphasis, .link].contains(self) { result.insert(.decoration) }
        if permitsSurface { result.insert(.surface) }
        return result
    }
}

/// A property of a role.
public enum DocumentStyleProperty: String, CaseIterable, Codable, Hashable, Sendable {
    case font, foreground, size, surface, weight, slant, decoration
    case leading, measure, alignment, firstLineIndent, before, after
    case indent, itemSpacing, markerPosition, markerKind
    /// The colors of data series, such as in a chart (format 4).
    case palette
    /// The box around a role: the space inside it, its lines and its rounded corners (format 5).
    case padding, border, radius
}

/// A font weight.
public enum StyleFontWeight: String, CaseIterable, Codable, Sendable {
    case normal, medium, semibold, bold, bolder
}

/// Upright or italic.
public enum StyleFontSlant: String, CaseIterable, Codable, Sendable {
    case normal, italic
}

/// A text decoration.
public enum StyleTextDecoration: String, CaseIterable, Codable, Sendable {
    case none, underline
    /// A line through the text (format 4).
    case lineThrough = "line-through"
}

/// The alignment of lines in a block.
public enum StyleAlignment: String, CaseIterable, Codable, Sendable {
    case start, center, end, justify
}

/// Whether list markers hang outside the text or sit inside it.
public enum StyleMarkerPosition: String, CaseIterable, Codable, Sendable {
    case outside, inside
}

/// The marker of a list item.
public enum StyleMarkerKind: String, CaseIterable, Codable, Sendable {
    case disc, circle, square, decimal
    case decimalLeadingZero = "decimal-leading-zero"
    case lowerAlpha = "lower-alpha"
    case upperAlpha = "upper-alpha"
    case lowerRoman = "lower-roman"
    case upperRoman = "upper-roman"

    /// Whether the marker fits the role: bullets for unordered lists,
    /// numbers for ordered ones.
    public func isAllowed(for role: DocumentStyleRole) -> Bool {
        switch self {
        case .disc, .circle, .square: role == .unorderedMarker
        default: role == .orderedMarker
        }
    }
}

/// Weight, slant and decoration a role sets on its text.
public struct SemanticTextOverrides: Codable, Equatable, Sendable {
    public var weight: StyleFontWeight?
    public var slant: StyleFontSlant?
    public var decoration: StyleTextDecoration?

    public init(weight: StyleFontWeight? = nil, slant: StyleFontSlant? = nil, decoration: StyleTextDecoration? = nil) {
        self.weight = weight
        self.slant = slant
        self.decoration = decoration
    }

    /// The properties that are set.
    public var properties: Set<DocumentStyleProperty> {
        var result = Set<DocumentStyleProperty>()
        if weight != nil { result.insert(.weight) }
        if slant != nil { result.insert(.slant) }
        if decoration != nil { result.insert(.decoration) }
        return result
    }
}

/// A spacing of a role: none, or a spacing step of the theme.
public enum StyleSpacingBinding: Codable, Equatable, Sendable {
    case zero
    case token(String)
}

/// The layout a role sets, by reference to the theme's scales.
public struct SemanticLayoutBindings: Codable, Equatable, Sendable {
    public var leadingRef: String?
    public var measureRef: String?
    public var alignment: StyleAlignment?
    public var firstLineIndent: StyleSpacingBinding?
    public var before: StyleSpacingBinding?
    public var after: StyleSpacingBinding?
    public var indent: StyleSpacingBinding?
    public var itemSpacing: StyleSpacingBinding?
    public var markerPosition: StyleMarkerPosition?

    public init(
        leadingRef: String? = nil, measureRef: String? = nil, alignment: StyleAlignment? = nil,
        firstLineIndent: StyleSpacingBinding? = nil, before: StyleSpacingBinding? = nil,
        after: StyleSpacingBinding? = nil, indent: StyleSpacingBinding? = nil,
        itemSpacing: StyleSpacingBinding? = nil, markerPosition: StyleMarkerPosition? = nil
    ) {
        self.leadingRef = leadingRef
        self.measureRef = measureRef
        self.alignment = alignment
        self.firstLineIndent = firstLineIndent
        self.before = before
        self.after = after
        self.indent = indent
        self.itemSpacing = itemSpacing
        self.markerPosition = markerPosition
    }

    /// The properties that are set.
    public var properties: Set<DocumentStyleProperty> {
        var result = Set<DocumentStyleProperty>()
        if leadingRef != nil { result.insert(.leading) }
        if measureRef != nil { result.insert(.measure) }
        if alignment != nil { result.insert(.alignment) }
        if firstLineIndent != nil { result.insert(.firstLineIndent) }
        if before != nil { result.insert(.before) }
        if after != nil { result.insert(.after) }
        if indent != nil { result.insert(.indent) }
        if itemSpacing != nil { result.insert(.itemSpacing) }
        if markerPosition != nil { result.insert(.markerPosition) }
        return result
    }
}

/// The pattern of a border line. The names are those of CSS and of DTCG's `strokeStyle`.
public enum StyleBorderStyle: String, CaseIterable, Codable, Sendable {
    case solid, dashed, dotted
}

/// A border of one side of a role: no line, or a line whose width is a spacing step and whose color is
/// a color of the theme.
public enum StyleBorderBinding: Codable, Hashable, Sendable {
    case zero
    case line(width: String, color: String, style: StyleBorderStyle)
}

/// The box a role sets, by reference to the theme's resources (format 5). What isn't set keeps the
/// default of the target.
///
/// Start and end follow the writing direction, as in CSS. Block is the direction in which paragraphs
/// follow each other, inline the direction of a line of text.
public struct SemanticBoxBindings: Codable, Equatable, Sendable {
    /// The space inside the box above and below its content.
    public var paddingBlock: StyleSpacingBinding?
    /// The space inside the box beside its content.
    public var paddingInline: StyleSpacingBinding?
    public var borderTop: StyleBorderBinding?
    public var borderEnd: StyleBorderBinding?
    public var borderBottom: StyleBorderBinding?
    public var borderStart: StyleBorderBinding?
    /// The radius of all four corners.
    public var radius: StyleSpacingBinding?

    public init(
        paddingBlock: StyleSpacingBinding? = nil, paddingInline: StyleSpacingBinding? = nil,
        borderTop: StyleBorderBinding? = nil, borderEnd: StyleBorderBinding? = nil,
        borderBottom: StyleBorderBinding? = nil, borderStart: StyleBorderBinding? = nil,
        radius: StyleSpacingBinding? = nil
    ) {
        self.paddingBlock = paddingBlock
        self.paddingInline = paddingInline
        self.borderTop = borderTop
        self.borderEnd = borderEnd
        self.borderBottom = borderBottom
        self.borderStart = borderStart
        self.radius = radius
    }

    /// The same padding and the same border on every side.
    public init(padding: StyleSpacingBinding? = nil, border: StyleBorderBinding?, radius: StyleSpacingBinding? = nil) {
        self.init(
            paddingBlock: padding, paddingInline: padding, borderTop: border, borderEnd: border,
            borderBottom: border, borderStart: border, radius: radius)
    }

    /// The borders that are set, clockwise from the top.
    var borders: [StyleBorderBinding] { [borderTop, borderEnd, borderBottom, borderStart].compactMap { $0 } }

    /// The properties that are set.
    public var properties: Set<DocumentStyleProperty> {
        var result = Set<DocumentStyleProperty>()
        if paddingBlock != nil || paddingInline != nil { result.insert(.padding) }
        if !borders.isEmpty { result.insert(.border) }
        if radius != nil { result.insert(.radius) }
        return result
    }
}

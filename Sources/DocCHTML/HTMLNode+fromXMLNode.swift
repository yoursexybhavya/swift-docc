/*
 This source file is part of the Swift.org open source project

 Copyright (c) 2026 Apple Inc. and the Swift project authors
 Licensed under Apache License v2.0 with Runtime Library Exception

 See https://swift.org/LICENSE.txt for license information
 See https://swift.org/CONTRIBUTORS.txt for Swift project authors
*/

#if canImport(FoundationXML)
// TODO: Consider other HTML rendering options as a future improvement (rdar://165755530)
private import FoundationXML
private import Foundation
#else
private import Foundation
#endif

/// Creates a new HTML node from an XML element string, or parses raw XML without invoking `XMLElement(xmlString:)`.
package extension HTMLNode {
    /// Parses a single XML element string into an HTML node, omitting XML comments and returning `nil` for invalid XML or unsupported tags.
    init?(xmlString: String) {
        guard let parsed = _HTMLXMLParser.parse(xmlString) else {
            return nil
        }
        self = parsed
    }

    init(verbatimCustomHeaderOrFooter: String) {
        self._storage = .verbatimCustomHeaderOrFooter(verbatimCustomHeaderOrFooter)
    }
}

private final class _HTMLXMLParser: NSObject, XMLParserDelegate {
    private struct OpenElement {
        let tag: HTMLNode._Tag?
        let attributes: [HTMLNode.Attribute]
        var contents: [HTMLNode] = []
        var pendingText = ""
    }

    private var stack: [OpenElement] = []
    private var rootNode: HTMLNode?
    private var didFail = false

    static func parse(_ xmlString: String) -> HTMLNode? {
        guard !xmlString.isEmpty else {
            return nil
        }
        let delegate = _HTMLXMLParser()
        let parser = XMLParser(data: Data(xmlString.utf8))
        parser.delegate = delegate
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        guard parser.parse(), !delegate.didFail else {
            return nil
        }
        return delegate.rootNode
    }

    private func flushPendingText() {
        guard !stack.isEmpty else { return }
        let text = stack[stack.count - 1].pendingText
        guard !text.isEmpty else { return }
        stack[stack.count - 1].pendingText = ""
        // Preserve preformatted whitespace while ignoring formatting whitespace between XML elements.
        if stack[stack.count - 1].tag == .pre || !text.allSatisfy(\.isWhitespace) {
            stack[stack.count - 1].contents.append(.text(text))
        }
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        flushPendingText()
        let tag = HTMLNode._Tag(rawValue: elementName.lowercased())
        var seenAttributes = Set<String>()
        var attributes: [HTMLNode.Attribute] = []
        attributes.reserveCapacity(attributeDict.count)
        for key in attributeDict.keys.sorted(by: {
            let lhs = $0.lowercased()
            let rhs = $1.lowercased()
            return lhs == rhs ? $0 > $1 : lhs < rhs
        }) {
            let lowercasedName = key.lowercased()
            guard seenAttributes.insert(lowercasedName).inserted else {
                continue
            }
            attributes.append(HTMLNode.Attribute(name: lowercasedName, value: attributeDict[key] ?? ""))
        }
        stack.append(OpenElement(tag: tag, attributes: attributes))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !stack.isEmpty else { return }
        stack[stack.count - 1].pendingText += string
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        guard !stack.isEmpty, let string = String(data: CDATABlock, encoding: .utf8) else {
            return
        }
        stack[stack.count - 1].pendingText += string
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        flushPendingText()
        guard let closed = stack.popLast(), let tag = closed.tag else {
            return
        }
        let node: HTMLNode = if tag.isVoid {
            ._voidElement(tag, attributes: closed.attributes)
        } else {
            ._element(tag, attributes: closed.attributes, contents: closed.contents)
        }
        if stack.isEmpty {
            rootNode = node
        } else {
            stack[stack.count - 1].contents.append(node)
        }
    }

    func parser(_ parser: XMLParser, parseErrorOccurred parseError: any Error) {
        didFail = true
        parser.abortParsing()
    }
}

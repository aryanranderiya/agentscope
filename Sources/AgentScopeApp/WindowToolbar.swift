import AppKit
import ProcessList

/// The window's toolbar: the resource tabs in the centre, how the list is arranged and the search field on the right.
///
/// Every item is the system's own, so it gets the current macOS look (Liquid Glass from macOS 26) and its behaviour for free.
final class WindowToolbar: NSObject, NSToolbarDelegate {
    private enum Item {
        static let metric = NSToolbarItem.Identifier("metric")
        static let list = NSToolbarItem.Identifier("list")
        static let search = NSToolbarItem.Identifier("search")
    }

    let toolbar = NSToolbar(identifier: "AgentScope")
    let metric: NSToolbarItemGroup
    let list: NSToolbarItemGroup
    let search = NSSearchToolbarItem(itemIdentifier: Item.search)

    override init() {
        metric = NSToolbarItemGroup(itemIdentifier: Item.metric, titles: Metric.allCases.map(\.rawValue), selectionMode: .selectOne, labels: nil, target: nil, action: nil)
        metric.label = "Resource"
        list = NSToolbarItemGroup(
            itemIdentifier: Item.list, images: ListView.allCases.map { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: $0.rawValue)! },
            selectionMode: .selectOne, labels: ListView.allCases.map(\.rawValue), target: nil, action: nil
        )
        list.label = "Arrange"
        for (item, view) in zip(list.subitems, ListView.allCases) { item.toolTip = view.help }
        if #available(macOS 27, *) {
            metric.role = .tabs
            list.role = .valueSelection
        }
        search.searchField.placeholderString = "Search"
        search.preferredWidthForSearchField = 220
        // Without a limit the field takes all spare width and pushes the tabs off centre.
        search.searchField.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
        super.init()
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        toolbar.centeredItemIdentifiers = [Item.metric]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [.flexibleSpace, Item.metric, .flexibleSpace, Item.list, Item.search] }
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(toolbar) }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        [metric, list, search].first { $0.itemIdentifier == identifier }
    }
}

private extension ListView {
    var symbol: String {
        switch self {
        case .processes: "list.bullet"
        case .owners: "list.bullet.indent"
        case .breakdown: "chart.pie"
        }
    }

    var help: String {
        switch self {
        case .processes: "Every process in one list"
        case .owners: "Grouped by agent and app"
        case .breakdown: "Where the memory and CPU go, adding up to everything"
        }
    }
}

/// The bar under the toolbar, as Finder shows while searching: whose processes to list, and what they add up to.
final class FilterBar: NSTitlebarAccessoryViewController {
    private static let height: CGFloat = 38, margin: CGFloat = 12, gap: CGFloat = 8

    let scope = NSSegmentedControl(labels: Scope.allCases.map(\.rawValue), trackingMode: .selectOne, target: nil, action: nil)
    let owner = NSButton(title: "", image: NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)!, target: nil, action: nil)
    let totals = NSTextField(labelWithString: "")

    override func loadView() {
        layoutAttribute = .bottom
        totals.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        totals.textColor = .secondaryLabelColor
        totals.setContentCompressionResistancePriority(.required, for: .horizontal)
        scope.setAccessibilityLabel("Whose processes")
        scope.setContentCompressionResistancePriority(.required, for: .horizontal)
        owner.imagePosition = .imageTrailing
        owner.lineBreakMode = .byTruncatingTail
        owner.symbolConfiguration = .init(pointSize: 9, weight: .semibold)
        owner.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if #available(macOS 26, *) {
            owner.bezelStyle = .glass
            owner.borderShape = .capsule
            scope.borderShape = .capsule
        } else {
            owner.bezelStyle = .rounded
        }

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let stack = NSStackView(views: [scope, owner, spacer, totals])
        stack.spacing = Self.gap
        stack.edgeInsets = NSEdgeInsets(top: 0, left: Self.margin, bottom: 6, right: Self.margin + 4)
        stack.frame.size.height = Self.height
        stack.heightAnchor.constraint(equalToConstant: Self.height).isActive = true
        view = stack
    }
}

import AppKit
import SwiftUI

private enum TabStripPalette {
    static let background = NSColor(name: "ExplorerTabStrip") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? .windowBackgroundColor
            : NSColor(srgbRed: 0.851, green: 0.855, blue: 0.875, alpha: 1)
    }
    static let active = NSColor(name: "ExplorerActiveTab") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? .controlBackgroundColor
            : NSColor(srgbRed: 0.953, green: 0.957, blue: 0.965, alpha: 1)
    }
}

private enum TabLayout {
    static var width: CGFloat { 220.pt }
    static var spacing: CGFloat { 3.pt }
    static var closeWidth: CGFloat { 27.pt }
    static var trailingInset: CGFloat { 4.pt }
    static var height: CGFloat { 31.pt }
    static var handleWidth: CGFloat { width - closeWidth - trailingInset }
}

// UI-TAB-001/002, FR-TAB-001/003/007/008; AT-UITAB-001/002,
// AT-TAB-001/003/007/008. EV-0373 + paired EV-0374 establish the menu states;
// EV-0379 and EV-0386 establish duplication and detached-window outcomes.
struct ExplorerTabStrip: View {
    @ObservedObject var store: ExplorerStore
    let width: CGFloat
    private final class DragState: ObservableObject {
        @Published var preview: TabDragPreview?
    }
    @StateObject private var drag = DragState()
    private var preview: TabDragPreview? { drag.preview }

    private var compact: Bool { width < 300.pt }
    private var stripWidth: CGFloat {
        min(CGFloat(store.tabs.count) * (TabLayout.width + TabLayout.spacing), max(0, width - 126.pt))
    }

    var body: some View {
        HStack(spacing: 0) {
            // Room for the native window buttons, which do not scale (MAC-074).
            Color.clear.frame(width: 80)
            if !compact {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: TabLayout.spacing) {
                            ForEach(store.tabs) { tab in
                                HStack(spacing: 0) {
                                    TabDragHandle(store: store, tab: tab, preview: $drag.preview)
                                    Button { store.closeTab(tab.id) } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9.pt))
                                            .foregroundStyle(.secondary)
                                            .frame(width: TabLayout.closeWidth, height: 28.pt)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(ChromeButtonStyle())
                                    .accessibilityLabel("Close tab \(tab.title)")
                                    .help("Close tab (⌘W)")
                                }
                                .padding(.trailing, TabLayout.trailingInset)
                                .frame(width: TabLayout.width, height: TabLayout.height)
                                .background(tab.id == store.activeTabID ? Color(nsColor: TabStripPalette.active) : Color.clear)
                                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 7.pt, topTrailingRadius: 7.pt))
                                .opacity(preview?.hides(tab.id) == true ? 0 : 1)
                                .offset(x: preview?.offset(for: tab.id) ?? 0)
                                .id(tab.id)
                            }
                        }
                        .padding(.top, 7.pt)
                    }
                    .onChange(of: store.activeTabID) { _, id in
                        if preview == nil { proxy.scrollTo(id, anchor: .center) }
                    }
                    .onChange(of: preview == nil) { _, finished in
                        if finished { proxy.scrollTo(store.activeTabID, anchor: .center) }
                    }
                    .onChange(of: width) { _, _ in proxy.scrollTo(store.activeTabID, anchor: .center) }
                }
                .frame(width: stripWidth, height: 38.pt)
            }
            Button(action: store.addTab) {
                Image(systemName: "plus")
                    .font(.system(size: 12.pt))
                    .frame(width: 34.pt, height: 32.pt)
                    .contentShape(Rectangle())
            }
            .buttonStyle(ChromeButtonStyle())
            .accessibilityLabel("New tab")
            .help("New tab (⌘T)")
            Spacer(minLength: 0)
        }
        .foregroundStyle(.primary)
        .frame(height: 38.pt)
        .background(Color(nsColor: TabStripPalette.background))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
        .accessibilityIdentifier("tab-strip")
    }
}

/// Keep the captured handle in its original slot until release. Only its
/// neighbors shift, so local pointer coordinates include any edge scrolling.
struct TabDragPreview: Equatable {
    enum Target: Equatable { case pressed, slot(Int), newWindow }
    let order: [UUID]
    let source: Int
    var target: Target = .pressed
    var id: UUID { order[source] }

    func hides(_ tab: UUID) -> Bool { tab == id && target != .pressed }

    func offset(for tab: UUID) -> CGFloat {
        guard case .slot(let destination) = target, let index = order.firstIndex(of: tab) else { return 0 }
        let pitch = TabLayout.width + TabLayout.spacing
        if source < index && index <= destination { return -pitch }
        if destination <= index && index < source { return pitch }
        return 0
    }

    func destination(displacement: CGFloat, inRow: Bool) -> Target {
        guard inRow else { return .newWindow }
        let steps = Int((displacement / (TabLayout.width + TabLayout.spacing)).rounded())
        return .slot(min(max(0, source + steps), order.count - 1))
    }
}

/// A noninteractive copy travels beyond the scroll view and window bounds.
@MainActor
private final class TabDragPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: TabLayout.width, height: TabLayout.height),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary]
        level = .floating
        hasShadow = true
        setAccessibilityElement(false)
    }

    func showTab(_ tab: BrowserTab, detaching: Bool) {
        contentView = NSHostingView(rootView:
            HStack(spacing: 7.pt) {
                Image(nsImage: ExplorerIcons.locationIcon(tab.url))
                    .resizable().frame(width: 18.pt, height: 18.pt)
                Text(tab.title).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                if detaching { Image(systemName: "macwindow.badge.plus") }
            }
            .font(.system(size: 12.pt))
            .padding(.horizontal, 9.pt)
            .frame(width: TabLayout.width, height: TabLayout.height)
            .background(Color(nsColor: TabStripPalette.active), in: RoundedRectangle(cornerRadius: 7.pt))
            .accessibilityHidden(true))
    }
}

@MainActor
private struct TabDragHandle: NSViewRepresentable {
    @ObservedObject var store: ExplorerStore
    let tab: BrowserTab
    @Binding var preview: TabDragPreview?

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    // The full NSButton title must not expand its hit region across the close
    // controls. Drawing already truncates the title within the handle's bounds.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TabDragButton, context: Context) -> CGSize? {
        CGSize(width: TabLayout.handleWidth, height: TabLayout.height)
    }

    func makeNSView(context: Context) -> TabDragButton {
        let button = TabDragButton()
        button.isBordered = false
        button.setButtonType(.momentaryPushIn)
        button.focusRingType = .none
        button.font = .systemFont(ofSize: 12.pt)
        button.registerForDraggedTypes(FileDragCoordinator.registeredTypes)
        updateNSView(button, context: context)
        return button
    }

    func updateNSView(_ button: TabDragButton, context: Context) {
        button.tabID = tab.id
        button.title = tab.title
        button.isActiveTab = tab.id == store.activeTabID
        button.toolTip = "\(BrowsingPresentation.path(tab.url))\nDrag to reorder or pull away from the tab row to open a new window."
        button.configureFileDrop(store: store, tab: tab)
        button.preview = $preview
        button.setAccessibilityRole(.radioButton)
        button.setAccessibilityLabel("Tab, \(tab.title)")
        button.setAccessibilityIdentifier("tab-\(tab.id.uuidString)")
        button.setAccessibilitySelected(button.isActiveTab)
        button.setAccessibilityValue(button.isActiveTab ? 1 : 0)
        if button.isActiveTab {
            store.focus.register(.tabs, owner: button) { [weak button] in
                guard let button, let window = button.window else { return false }
                return window.makeFirstResponder(button)
            }
        } else {
            store.focus.unregister(.tabs, owner: button)
        }
        button.needsDisplay = true
    }

    static func dismantleNSView(_ button: TabDragButton, coordinator: Coordinator) {
        coordinator.store?.focus.unregister(.tabs, owner: button)
        button.endEventMonitoring()
    }

    final class Coordinator {
        weak var store: ExplorerStore?
        init(store: ExplorerStore) { self.store = store }
    }
}

/// Owns only input transport. Navigation, tab lifetime and window ownership stay
/// in ExplorerStore/ExplorerApplication. AppKit delivers a captured pointer
/// gesture to its initial view. File-drop reception has a separate shared
/// destination, so receiving a file never enters the tab-detachment gesture.
@MainActor
final class TabDragButton: PointerHoverButton {
    weak var store: ExplorerStore? {
        didSet { if oldValue !== store { dismissContextMenu(); endPointerTracking() } }
    }
    var tabID = UUID() {
        didSet { if oldValue != tabID { dismissContextMenu(); endPointerTracking() } }
    }
    private var contextMenu: ContextMenuPanelController?
    var isActiveTab = false
    var preview: Binding<TabDragPreview?>?
    private struct Gesture {
        var preview: TabDragPreview
        let down: NSPoint
        let grab: NSPoint
        var point: NSPoint
        var panel: TabDragPanel?
    }
    private var gesture: Gesture?
    private var eventMonitor: Any?
    private var trackingTask: Task<Void, Never>?
    private var fileDropDestination: FileDragDestination?
    private var fileDropBinding: FileDropBinding?
    private var isFileDropHighlighted = false
    private var ordinaryToolTip: String?

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    func configureFileDrop(store: ExplorerStore, tab: BrowserTab) {
        let updatedToolTip = toolTip
        if self.store !== store {
            clearFileDrop()
            self.store = store
            fileDropDestination = FileDragCoordinator.shared.makeDestination(store: store)
        }
        let binding = store.fileDropBinding(destinationURL: tab.url,
                                             expectedDestinationIdentity: tab.directoryIdentity,
                                             tabID: tab.id)
        if binding != fileDropBinding {
            clearFileDrop()
            fileDropBinding = binding
        }
        ordinaryToolTip = updatedToolTip
        toolTip = updatedToolTip
    }

    override func wantsPeriodicDraggingUpdates() -> Bool { true }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { updateFileDrop(sender) }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { updateFileDrop(sender) }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        !updateFileDrop(sender).isEmpty
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        defer { clearFileDrop() }
        guard let binding = currentFileDropBinding() else { return false }
        return fileDropDestination?.accept(sender, binding: binding) ?? false
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) { clearFileDrop() }
    override func draggingEnded(_ sender: any NSDraggingInfo) { clearFileDrop() }
    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) { clearFileDrop() }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow !== window { dismissContextMenu(); endPointerTracking() }
        if newWindow == nil { clearFileDrop() }
        super.viewWillMove(toWindow: newWindow)
    }

    private func updateFileDrop(_ info: any NSDraggingInfo) -> NSDragOperation {
        guard let store, let binding = currentFileDropBinding(), let fileDropDestination else {
            clearFileDrop()
            return []
        }
        // Hover activation changes receiverActiveTabID. Derive the next binding
        // directly from the live store rather than waiting for a SwiftUI update.
        if binding != fileDropBinding {
            clearFileDrop()
            fileDropBinding = binding
        }
        let id = binding.tabID
        let hover: FileDropHover? = store.activeTabID == id ? nil
            : FileDropHover(id: "tab:" + id.uuidString) { [weak store] in
                store?.activateTab(id)
            }
        let operation = fileDropDestination.update(info, binding: binding, hover: hover)
        isFileDropHighlighted = !operation.isEmpty || fileDropDestination.isPreparing
        toolTip = fileDropDestination.refusalReason
            ?? (fileDropDestination.isPreparing ? "Checking drop destination…" : "Drop into \(title)")
        needsDisplay = true
        return operation
    }

    private func currentFileDropBinding() -> FileDropBinding? {
        guard let store, let tab = store.tabs.first(where: { $0.id == tabID }) else { return nil }
        return store.fileDropBinding(destinationURL: tab.url,
            expectedDestinationIdentity: tab.directoryIdentity, tabID: tab.id)
    }

    private func clearFileDrop() {
        fileDropDestination?.invalidate()
        isFileDropHighlighted = false
        toolTip = ordinaryToolTip
        needsDisplay = true
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { store?.focus.focused(.tabs); needsDisplay = true }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        needsDisplay = true
        return accepted
    }

    override func draw(_ dirtyRect: NSRect) {
        if pointerHover.isHovered, isEnabled, gesture?.panel == nil {
            ExplorerHoverPalette.drawControl(in: bounds.insetBy(dx: 1, dy: 2))
        }
        if isFileDropHighlighted {
            NSColor.controlAccentColor.setStroke()
            let border = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 2), xRadius: 4.pt, yRadius: 4.pt)
            border.lineWidth = 2
            border.stroke()
        }
        let iconSide = 18.pt
        let locationIcon = store?.tabs.first(where: { $0.id == tabID }).map { ExplorerIcons.locationIcon($0.url) } ?? ExplorerIcons.folder
        locationIcon.draw(in: NSRect(x: 9.pt, y: (bounds.height - iconSide) / 2, width: iconSide, height: iconSide))
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12.pt),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph
        ]
        let text = NSAttributedString(string: title, attributes: attributes)
        text.draw(in: NSRect(x: 34.pt, y: (bounds.height - 16.pt) / 2, width: max(0, bounds.width - 38.pt), height: 16.pt))
        if window?.firstResponder === self {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 3), xRadius: 3.pt, yRadius: 3.pt)
            outline.lineWidth = 1.5
            outline.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        clearFileDrop()
        endPointerTracking()
        if event.modifierFlags.contains(.control) {
            showContextMenu(at: convert(event.locationInWindow, from: nil), keyboard: false)
            return
        }
        guard let window, let store else { return }
        window.makeFirstResponder(self)
        guard store.canDetachTab(tabID), let index = store.tabs.firstIndex(where: { $0.id == tabID }) else {
            store.activateTab(tabID)
            return
        }
        let point = event.locationInWindow
        let pressed = TabDragPreview(order: store.tabs.map(\.id), source: index)
        gesture = Gesture(preview: pressed, down: point, grab: convert(point, from: nil), point: point)
        preview?.wrappedValue = pressed
        store.activateTab(tabID)
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] incoming in
            guard incoming.keyCode == 53, let self, self.gesture != nil else { return incoming }
            self.endPointerTracking()
            return nil
        }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(lostFocus), name: NSWindow.didResignKeyNotification, object: window)
        center.addObserver(self, selector: #selector(lostFocus), name: NSApplication.didResignActiveNotification, object: nil)
        // Continue scrolling while held still. Allow a queued mouse-up to arrive
        // before treating a missing button as a lost gesture.
        trackingTask = Task { [weak self] in
            var released = false
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(40)) } catch { return }
                guard let self, let drag = self.gesture else { return }
                if NSEvent.pressedMouseButtons & 1 == 0 {
                    if released { self.endPointerTracking(); return }
                    released = true
                } else {
                    released = false
                    if drag.panel != nil { self.updateDrag(at: drag.point, scroll: true) }
                }
            }
        }
    }

    @objc private func lostFocus(_ notification: Notification) { endPointerTracking() }

    override func mouseDragged(with event: NSEvent) {
        guard let drag = gesture else { return }
        let point = event.locationInWindow
        // Six window points avoids mistaking a click or scroll for a drag.
        guard drag.panel != nil || hypot(point.x - drag.down.x, point.y - drag.down.y) >= 6 else { return }
        updateDrag(at: point, scroll: false)
    }

    private func target(at point: NSPoint, drag: Gesture) -> TabDragPreview.Target? {
        guard let store, let window, store.activeTabID == drag.preview.id,
              store.canDetachTab(tabID), store.tabs.elementsEqual(drag.preview.order, by: { $0.id == $1 }) else { return nil }
        let local = convert(point, from: nil)
        // Native tolerance for a slightly diagonal reorder, including the top padding.
        let row = bounds.insetBy(dx: 0, dy: -12.pt)
        let inRow = window.frame.contains(window.convertPoint(toScreen: point))
            && local.y >= row.minY && local.y <= row.maxY
        return drag.preview.destination(displacement: local.x - drag.grab.x, inRow: inRow)
    }

    private func updateDrag(at point: NSPoint, scroll: Bool) {
        guard var drag = gesture, let window, let store, var next = target(at: point, drag: drag) else {
            endPointerTracking()
            return
        }
        if scroll, case .slot = next, let clip = enclosingScrollView?.contentView {
            let x = clip.convert(point, from: nil).x
            let step: CGFloat = x < clip.bounds.minX + 26.pt ? -20.pt : x > clip.bounds.maxX - 26.pt ? 20.pt : 0
            if step != 0 {
                let shifted = clip.constrainBoundsRect(clip.bounds.offsetBy(dx: step, dy: 0))
                clip.scroll(to: shifted.origin)
                next = target(at: point, drag: drag) ?? next
            }
        }
        let panel = drag.panel ?? TabDragPanel()
        let detaching = next == .newWindow
        if drag.panel == nil || detaching != (drag.preview.target == .newWindow) {
            panel.showTab(store.activeTab, detaching: detaching)
        }
        let position = window.convertPoint(toScreen: point)
        let grabY = isFlipped ? bounds.height - drag.grab.y : drag.grab.y
        panel.setFrameOrigin(NSPoint(x: position.x - drag.grab.x, y: position.y - grabY))
        if drag.panel == nil {
            panel.orderFront(nil)
            NSCursor.closedHand.push()
        }
        NSCursor.closedHand.set()
        drag.point = point
        drag.panel = panel
        drag.preview.target = next
        gesture = drag
        if preview?.wrappedValue != drag.preview { preview?.wrappedValue = drag.preview }
    }

    override func mouseUp(with event: NSEvent) {
        guard let drag = gesture else { return }
        let destination = target(at: event.locationInWindow, drag: drag)
        let screenPoint = window?.convertPoint(toScreen: event.locationInWindow)
        endPointerTracking()
        guard drag.panel != nil else { return }
        switch destination {
        case .slot(let index): store?.moveTab(drag.preview.id, to: index)
        case .newWindow: store?.detachTab(drag.preview.id, at: screenPoint)
        default: break
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 && gesture != nil { endPointerTracking(); return }
        if event.keyCode == 109 && event.modifierFlags.contains(.shift) {
            showKeyboardContextMenu()
            return
        }
        if event.keyCode == 36 || event.keyCode == 49 || event.keyCode == 76 {
            store?.activateTab(tabID)
            return
        }
        super.keyDown(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if gesture != nil { endPointerTracking() }
        else { super.cancelOperation(sender) }
    }

    override func rightMouseDown(with event: NSEvent) {
        showContextMenu(at: convert(event.locationInWindow, from: nil), keyboard: false)
    }

    override func accessibilityPerformPress() -> Bool {
        store?.activateTab(tabID)
        return store != nil
    }

    override func accessibilityPerformShowMenu() -> Bool { showKeyboardContextMenu() }

    func endEventMonitoring() {
        dismissContextMenu()
        endPointerTracking()
        clearFileDrop()
    }

    private func endPointerTracking() {
        guard let drag = gesture else { return }
        gesture = nil
        trackingTask?.cancel()
        trackingTask = nil
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: nil)
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        if let panel = drag.panel {
            panel.orderOut(nil)
            NSCursor.pop()
        }
        if preview?.wrappedValue?.id == drag.preview.id { preview?.wrappedValue = nil }
        needsDisplay = true
    }

    @discardableResult
    private func showKeyboardContextMenu() -> Bool {
        showContextMenu(at: NSPoint(x: 8, y: bounds.maxY), keyboard: true)
    }

    @discardableResult
    private func showContextMenu(at point: NSPoint, keyboard: Bool) -> Bool {
        dismissContextMenu()
        guard let store, window != nil, store.tabs.contains(where: { $0.id == tabID }) else { return false }
        let target = tabID
        store.cancelPointerRename()
        let presentation = ContextMenuPanelController(
            menu: makeContextMenu(), title: "Tab actions", accessibilityIdentifier: "explorer-tab-context-menu",
            origin: self, point: point, keyboard: keyboard,
            isCurrent: { [weak self, weak store] in
                guard let self, let store else { return false }
                return self.store === store && self.tabID == target && store.tabs.contains { $0.id == target }
            },
            onDismiss: { [weak self] _ in self?.contextMenu = nil })
        contextMenu = presentation
        presentation.show()
        return true
    }

    private func dismissContextMenu() {
        let presentation = contextMenu
        contextMenu = nil
        presentation?.dismiss(reason: .replacement)
    }

    func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        addMenuItem("Close tab", id: "close", action: #selector(closeTab(_:)), glyph: .close, to: menu)
        addMenuItem("Close other tabs", id: "close-others", action: #selector(closeOtherTabs(_:)),
                    enabled: (store?.tabs.count ?? 0) > 1, to: menu)
        addMenuItem("Close tabs to the right", id: "close-right", action: #selector(closeRightTabs(_:)),
                    enabled: store?.tabs.last?.id != tabID, to: menu)
        addMenuItem("Duplicate tab", id: "duplicate", action: #selector(duplicateTab(_:)), glyph: .duplicate, to: menu)
        menu.addItem(.separator())
        addMenuItem("Move Tab to New Window", id: "detach", action: #selector(detachTab(_:)),
                    enabled: store?.canDetachTab(tabID) == true, glyph: .newWindow, to: menu)
        return menu
    }

    private func addMenuItem(_ title: String, id: String, action: Selector, enabled: Bool = true,
                             glyph: MenuIcons.Glyph? = nil, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.identifier = .init("context-tab-" + id)
        item.target = self
        item.representedObject = tabID
        item.isEnabled = enabled
        item.image = glyph?.image
        menu.addItem(item)
    }

    private func contextTab(for sender: NSMenuItem) -> UUID? {
        guard let id = sender.representedObject as? UUID, id == tabID,
              store?.tabs.contains(where: { $0.id == id }) == true else { return nil }
        return id
    }

    @objc private func closeTab(_ sender: NSMenuItem) {
        if let id = contextTab(for: sender) { store?.closeTab(id) }
    }

    @objc private func closeOtherTabs(_ sender: NSMenuItem) {
        guard let id = contextTab(for: sender), let store, store.tabs.count > 1 else { return }
        store.closeOtherTabs(id)
    }

    @objc private func closeRightTabs(_ sender: NSMenuItem) {
        guard let id = contextTab(for: sender), let store, store.tabs.last?.id != id else { return }
        store.closeTabsToRight(id)
    }

    @objc private func duplicateTab(_ sender: NSMenuItem) {
        if let id = contextTab(for: sender) { store?.duplicateTab(id) }
    }

    @objc private func detachTab(_ sender: NSMenuItem) {
        guard let id = contextTab(for: sender), let store, store.canDetachTab(id) else { return }
        store.detachTab(id, at: nil)
    }
}

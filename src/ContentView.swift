import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

struct VisualEffectNSView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

struct VisualEffectBackground: View {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var extraOpacity: Double = 0.10

    var body: some View {
        ZStack {
            VisualEffectNSView(material: material, blendingMode: blendingMode)
            Color(nsColor: .windowBackgroundColor)
                .opacity(extraOpacity)
        }
    }
}

struct NativeSearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var onSubmit: () -> Void
    var onCancel: () -> Void
    var onTab: () -> Void = {}
    var onDeleteWhenEmpty: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = placeholder
        field.delegate = context.coordinator
        field.focusRingType = .none
        field.isBordered = false
        field.drawsBackground = false
        field.font = NSFont.systemFont(ofSize: 20, weight: .regular)
        if let cell = field.cell as? NSSearchFieldCell {
            cell.searchButtonCell = nil
            cell.cancelButtonCell = nil
        }
        field.sendsSearchStringImmediately = true
        field.sendsWholeSearchString = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            field.window?.makeFirstResponder(field)
        }
        return field
    }

    func updateNSView(_ nsView: NSSearchField, context: Context) {
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
        if nsView.placeholderString != placeholder {
            nsView.placeholderString = placeholder
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: NativeSearchField

        init(_ parent: NativeSearchField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSSearchField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                parent.onSubmit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancel()
                return true
            }
            if commandSelector == #selector(NSResponder.insertTab(_:)) {
                parent.onTab()
                return true
            }
            if commandSelector == #selector(NSResponder.deleteBackward(_:)) && parent.text.isEmpty {
                parent.onDeleteWhenEmpty()
                return true
            }
            return false
        }
    }
}

final class IconImageLoader: ObservableObject {
    @Published var image: NSImage?
    private var loadedKey: String = ""

    func load(item: AppItem, cacheVersion: Int) {
        let key = "\(item.id)|\(cacheVersion)"
        if loadedKey == key, image != nil { return }
        loadedKey = key

        if let cached = IconCache.shared.cachedIcon(for: item) {
            self.image = cached
            return
        }
        self.image = nil
        IconCache.shared.loadIcon(for: item) { [weak self] loaded in
            guard let self, self.loadedKey == key else { return }
            self.image = loaded
        }
    }
}

struct AppIconView: View {
    let item: AppItem
    let size: CGFloat
    let cacheVersion: Int

    @StateObject private var loader = IconImageLoader()

    var body: some View {
        Group {
            if let img = loader.image {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(Color.secondary.opacity(0.15))
                    .overlay(
                        Image(systemName: "app.dashed")
                            .font(.system(size: size * 0.4))
                            .foregroundColor(.secondary)
                    )
            }
        }
        .frame(width: size, height: size)
        .onAppear {
            loader.load(item: item, cacheVersion: cacheVersion)
        }
        .onChange(of: cacheVersion) { newVal in
            loader.load(item: item, cacheVersion: newVal)
        }
    }
}

final class HoverState: ObservableObject {
    @Published var isHovering = false
}

final class MiddleClickNSView: NSView {
    static var isThreeFingerTapHitTest = false
    var action: () -> Void = {}

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        if Self.isThreeFingerTapHitTest {
            return bounds.contains(local) ? self : nil
        }
        guard let event = NSApp.currentEvent else { return nil }
        if (event.type == .otherMouseDown || event.type == .otherMouseUp) && event.buttonNumber == 2 {
            return bounds.contains(local) ? self : nil
        }
        return nil
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber != 2 {
            super.otherMouseDown(with: event)
        }
    }

    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2 {
            let local = convert(event.locationInWindow, from: nil)
            if bounds.contains(local) {
                action()
            }
        } else {
            super.otherMouseUp(with: event)
        }
    }
}

struct MiddleClickCatcher: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> MiddleClickNSView {
        let view = MiddleClickNSView()
        view.action = action
        return view
    }

    func updateNSView(_ nsView: MiddleClickNSView, context: Context) {
        nsView.action = action
    }
}

extension View {
    func onMiddleClick(_ action: @escaping () -> Void) -> some View {
        overlay(MiddleClickCatcher(action: action))
    }
}

final class DragCoordinator: ObservableObject {
    @Published var isJiggleMode = false
    @Published var justPoppedAppID: String? = nil
    @Published var draggingItem: AppItem? = nil
    @Published var dragLocation: CGPoint = .zero
    @Published var hoveredAppID: String? = nil
    @Published var hoveredFolderID: UUID? = nil
    @Published var hoveredCategoryID: UUID? = nil

    var appFrames: [String: CGRect] = [:]
    var folderFrames: [UUID: CGRect] = [:]
    var categoryFrames: [UUID: CGRect] = [:]
    private var popWorkItem: DispatchWorkItem?

    func enterJiggleMode(popping appID: String) {
        popWorkItem?.cancel()
        withAnimation(.spring(response: 0.18, dampingFraction: 0.58)) {
            isJiggleMode = true
            justPoppedAppID = appID
        }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.spring(response: 0.20, dampingFraction: 0.68)) {
                self?.justPoppedAppID = nil
            }
        }
        popWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16, execute: work)
    }

    func exitJiggleMode() {
        popWorkItem?.cancel()
        withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
            isJiggleMode = false
            justPoppedAppID = nil
            draggingItem = nil
            hoveredAppID = nil
            hoveredFolderID = nil
            hoveredCategoryID = nil
        }
    }

    func updateDrag(item: AppItem, location: CGPoint) {
        if draggingItem?.id != item.id {
            draggingItem = item
        }
        dragLocation = location

        var nextApp: String? = nil
        var nextFolder: UUID? = nil
        var nextCat: UUID? = nil

        for (catID, rect) in categoryFrames where rect.contains(location) {
            nextCat = catID
            break
        }
        if nextCat == nil {
            for (fid, rect) in folderFrames where rect.contains(location) {
                nextFolder = fid
                break
            }
        }
        if nextCat == nil && nextFolder == nil {
            for (aid, rect) in appFrames where aid != item.id && rect.contains(location) {
                nextApp = aid
                break
            }
        }

        if hoveredAppID != nextApp || hoveredFolderID != nextFolder || hoveredCategoryID != nextCat {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.76)) {
                hoveredAppID = nextApp
                hoveredFolderID = nextFolder
                hoveredCategoryID = nextCat
            }
        }
    }

    func endDrag(store: AppStore) {
        guard let dragged = draggingItem else { return }
        let targetApp = hoveredAppID
        let targetFolder = hoveredFolderID
        let targetCat = hoveredCategoryID

        draggingItem = nil
        hoveredAppID = nil
        hoveredFolderID = nil
        hoveredCategoryID = nil

        if let catID = targetCat {
            let isMultiTag = NSEvent.modifierFlags.contains(.command)
            withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                store.assignApp(dragged.id, to: catID, exclusive: !isMultiTag)
            }
        } else if let folderID = targetFolder {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                store.addApp(dragged.id, toFolder: folderID)
            }
        } else if let targetID = targetApp, targetID != dragged.id {
            withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                store.createFolder(merging: dragged.id, onto: targetID)
            }
        }
    }
}

final class JiggleAnimState: ObservableObject {
    @Published var angle: Double = 0
}

struct JiggleModifier: ViewModifier {
    let isJiggling: Bool
    let seed: Int
    @StateObject private var state = JiggleAnimState()

    private var baseAngle: Double {
        (seed % 2 == 0) ? 2.1 : -2.1
    }

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(isJiggling ? state.angle : 0))
            .onAppear {
                if isJiggling { startJiggle() }
            }
            .onChange(of: isJiggling) { active in
                if active {
                    startJiggle()
                } else {
                    withAnimation(.easeOut(duration: 0.12)) {
                        state.angle = 0
                    }
                }
            }
    }

    private func startJiggle() {
        state.angle = -baseAngle
        let delay = Double(abs(seed) % 5) * 0.025
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            withAnimation(.easeInOut(duration: 0.13).repeatForever(autoreverses: true)) {
                state.angle = baseAngle
            }
        }
    }
}

struct AppGridCell: View {
    let item: AppItem
    let iconSize: CGFloat
    let cacheVersion: Int
    @ObservedObject var store: AppStore
    @ObservedObject var dragCoordinator: DragCoordinator
    var folderContextID: UUID? = nil
    var isBatchPinMode: Bool = false

    @StateObject private var hover = HoverState()

    private var isDropTargeted: Bool {
        folderContextID == nil && dragCoordinator.hoveredAppID == item.id
    }

    private var isBeingDragged: Bool {
        folderContextID == nil && dragCoordinator.draggingItem?.id == item.id
    }

    private var isJustPopped: Bool {
        folderContextID == nil && dragCoordinator.justPoppedAppID == item.id
    }

    private var iconScale: CGFloat {
        if isJustPopped { return 1.18 }
        if isDropTargeted { return 0.80 }
        if hover.isHovering && !dragCoordinator.isJiggleMode { return 1.06 }
        return 1.0
    }

    var body: some View {
        Button {
            if dragCoordinator.isJiggleMode {
                return
            } else if isBatchPinMode {
                store.togglePin(item.id)
            } else {
                store.launch(item)
            }
        } label: {
            VStack(spacing: 3) {
                ZStack(alignment: .topTrailing) {
                    ZStack {
                        if isDropTargeted {
                            RoundedRectangle(cornerRadius: iconSize * 0.26, style: .continuous)
                                .fill(.ultraThinMaterial)
                                .overlay(
                                    RoundedRectangle(cornerRadius: iconSize * 0.26, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.40), lineWidth: 1)
                                )
                                .frame(width: iconSize * 1.18, height: iconSize * 1.18)
                                .shadow(color: .black.opacity(0.20), radius: 10, y: 4)
                                .transition(.scale(scale: 0.76).combined(with: .opacity))
                        }

                        AppIconView(item: item, size: iconSize, cacheVersion: cacheVersion)
                            .shadow(color: .black.opacity(isJustPopped ? 0.30 : (hover.isHovering ? 0.26 : 0.12)), radius: isJustPopped ? 12 : (hover.isHovering ? 8 : 4), y: isJustPopped ? 5 : 2)
                            .scaleEffect(iconScale)
                    }
                    .frame(width: iconSize, height: iconSize)

                    if isBatchPinMode {
                        Image(systemName: store.isPinned(item.id) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(store.isPinned(item.id) ? .white : .secondary, store.isPinned(item.id) ? Color.orange : Color.black.opacity(0.25))
                            .offset(x: 4, y: -4)
                    } else if store.isPinned(item.id) && store.selection != .pinned {
                        Image(systemName: "star.circle.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(.white, .orange)
                            .offset(x: 3, y: -3)
                    }
                }

                Text(item.name)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(hover.isHovering && !isDropTargeted && !dragCoordinator.isJiggleMode ? Color.primary.opacity(0.08) : Color.clear)
            )
            .opacity(isBeingDragged ? 0.0 : 1.0)
            .modifier(JiggleModifier(isJiggling: dragCoordinator.isJiggleMode && folderContextID == nil && !isBatchPinMode && !isBeingDragged, seed: item.id.hashValue))
            .animation(.easeOut(duration: 0.12), value: hover.isHovering)
            .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isDropTargeted)
            .animation(.spring(response: 0.20, dampingFraction: 0.62), value: isJustPopped)
        }
        .buttonStyle(.plain)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        if folderContextID == nil {
                            dragCoordinator.appFrames[item.id] = geo.frame(in: .named("AppDeckRoot"))
                        }
                    }
                    .onChange(of: geo.frame(in: .named("AppDeckRoot"))) { frame in
                        if folderContextID == nil {
                            dragCoordinator.appFrames[item.id] = frame
                        }
                    }
            }
        )
        .onMiddleClick {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.75)) {
                store.togglePin(item.id)
            }
        }
        .onHover { hovering in
            hover.isHovering = hovering
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: dragCoordinator.isJiggleMode ? 0.01 : 0.28)
                .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named("AppDeckRoot")))
                .onChanged { value in
                    guard folderContextID == nil, !isBatchPinMode else { return }
                    switch value {
                    case .first(true):
                        break
                    case .second(true, nil):
                        dragCoordinator.enterJiggleMode(popping: item.id)
                    case .second(true, let drag?):
                        if !dragCoordinator.isJiggleMode {
                            dragCoordinator.enterJiggleMode(popping: item.id)
                        }
                        dragCoordinator.updateDrag(item: item, location: drag.location)
                    default:
                        break
                    }
                }
                .onEnded { _ in
                    guard folderContextID == nil, !isBatchPinMode else { return }
                    dragCoordinator.endDrag(store: store)
                }
        )
        .contextMenu {
            Button {
                store.launch(item)
            } label: {
                Label("打开", systemImage: "arrow.up.forward.app")
            }

            if let fid = folderContextID {
                Button {
                    store.setFolderDefaultApp(folderID: fid, appID: item.id)
                } label: {
                    Label("设为默认打开软件", systemImage: "bolt.circle")
                }

                Button {
                    store.setFolderCover(folderID: fid, appID: item.id)
                } label: {
                    Label("设为文件夹封面图标", systemImage: "photo")
                }

                Button {
                    store.removeApp(item.id, fromFolder: fid)
                } label: {
                    Label("从文件夹移出", systemImage: "folder.badge.minus")
                }

                Divider()
            }

            Button {
                store.togglePin(item.id)
            } label: {
                Label(
                    store.isPinned(item.id) ? "取消常用置顶" : "设为常用置顶",
                    systemImage: store.isPinned(item.id) ? "star.slash" : "star"
                )
            }

            Menu("移动到分类") {
                ForEach(store.config.categories) { category in
                    Button {
                        store.assignApp(item.id, to: category.id, exclusive: true)
                    } label: {
                        Label(category.name, systemImage: category.symbolName)
                    }
                }
            }

            Menu("添加到分类（多标签）") {
                ForEach(store.config.categories) { category in
                    Button {
                        store.assignApp(item.id, to: category.id, exclusive: false)
                    } label: {
                        Label(category.name, systemImage: category.symbolName)
                    }
                }
            }

            if case .category(let currentCatID) = store.selection {
                Button {
                    store.removeApp(item.id, from: currentCatID)
                } label: {
                    Label("从当前分类移除", systemImage: "folder.badge.minus")
                }
            }

            Divider()

            Button {
                store.revealInFinder(item)
            } label: {
                Label("在访达中显示", systemImage: "finder")
            }

            Button {
                store.toggleHide(item.id)
            } label: {
                Label(
                    store.isHidden(item.id) ? "取消隐藏" : "隐藏此应用",
                    systemImage: store.isHidden(item.id) ? "eye" : "eye.slash"
                )
            }
        }
    }
}

final class DropTargetState: ObservableObject {
    @Published var isTargeted = false
}

struct FolderGridCell: View {
    let folder: AppFolder
    let members: [AppItem]
    let coverItem: AppItem
    let iconSize: CGFloat
    let cacheVersion: Int
    @ObservedObject var store: AppStore
    @ObservedObject var dragCoordinator: DragCoordinator
    var isBatchPinMode: Bool = false
    let onOpen: () -> Void
    let onRename: () -> Void

    @StateObject private var hover = HoverState()
    @StateObject private var dropState = DropTargetState()

    private var isTargeted: Bool {
        dropState.isTargeted || dragCoordinator.hoveredFolderID == folder.id
    }

    private var defaultMember: AppItem? {
        guard let defaultID = folder.defaultAppID else { return nil }
        return members.first(where: { $0.id == defaultID })
    }

    var body: some View {
        Button {
            if dragCoordinator.isJiggleMode {
                onOpen()
            } else if isBatchPinMode {
                store.toggleFolderPin(folder.id)
            } else if let def = defaultMember {
                store.launch(def)
            } else {
                onOpen()
            }
        } label: {
            VStack(spacing: 3) {
                ZStack(alignment: .bottomTrailing) {
                    ZStack(alignment: .topTrailing) {
                        AppIconView(item: coverItem, size: iconSize, cacheVersion: cacheVersion)
                            .shadow(color: .black.opacity(hover.isHovering ? 0.28 : 0.14), radius: hover.isHovering ? 8 : 4, y: 2)
                            .scaleEffect(isTargeted ? 1.12 : (hover.isHovering ? 1.06 : 1.0))

                        if isBatchPinMode {
                            Image(systemName: folder.isPinned ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(folder.isPinned ? .white : .secondary, folder.isPinned ? Color.orange : Color.black.opacity(0.25))
                                .offset(x: 4, y: -4)
                        } else if folder.isPinned && store.selection != .pinned {
                            Image(systemName: "star.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.white, .orange)
                                .offset(x: 3, y: -3)
                        }
                    }

                    HStack(spacing: 2) {
                        Image(systemName: defaultMember != nil ? "bolt.fill" : "folder.fill")
                            .font(.system(size: 8.5, weight: .bold))
                        Text("\(members.count)")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        Capsule()
                            .fill(defaultMember != nil ? Color.accentColor.opacity(0.9) : Color.black.opacity(0.65))
                            .overlay(
                                Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.6)
                            )
                    )
                    .offset(x: 3, y: 2)
                }

                Text(defaultMember?.name ?? folder.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        isTargeted
                            ? Color.accentColor.opacity(0.20)
                            : (hover.isHovering ? Color.primary.opacity(0.08) : Color.clear)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isTargeted ? Color.accentColor.opacity(0.8) : Color.clear, lineWidth: 1.5)
            )
            .modifier(JiggleModifier(isJiggling: dragCoordinator.isJiggleMode && !isBatchPinMode, seed: folder.id.hashValue))
            .animation(.easeOut(duration: 0.12), value: hover.isHovering)
            .animation(.spring(response: 0.24, dampingFraction: 0.76), value: isTargeted)
        }
        .buttonStyle(.plain)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        dragCoordinator.folderFrames[folder.id] = geo.frame(in: .named("AppDeckRoot"))
                    }
                    .onChange(of: geo.frame(in: .named("AppDeckRoot"))) { frame in
                        dragCoordinator.folderFrames[folder.id] = frame
                    }
            }
        )
        .onMiddleClick {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.75)) {
                store.toggleFolderPin(folder.id)
            }
        }
        .help(defaultMember != nil ? "单击打开「\(defaultMember!.name)」（右键可展开文件夹）" : "单击展开文件夹")
        .onHover { hovering in
            hover.isHovering = hovering
        }
        .onDrop(of: [UTType.text], isTargeted: $dropState.isTargeted) { providers in
            guard let provider = providers.first else { return false }
            dropState.isTargeted = false
            provider.loadObject(ofClass: NSString.self) { object, _ in
                if let appID = object as? String {
                    DispatchQueue.main.async {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                            store.addApp(appID, toFolder: folder.id)
                        }
                    }
                }
            }
            return true
        }
        .contextMenu {
            Button {
                onOpen()
            } label: {
                Label("打开文件夹", systemImage: "folder")
            }

            Button {
                store.toggleFolderPin(folder.id)
            } label: {
                Label(
                    folder.isPinned ? "取消常用置顶" : "设为常用置顶",
                    systemImage: folder.isPinned ? "star.slash" : "star"
                )
            }

            Menu("设置默认打开软件") {
                ForEach(members) { member in
                    Button {
                        store.setFolderDefaultApp(folderID: folder.id, appID: member.id)
                    } label: {
                        if folder.defaultAppID == member.id {
                            Label(member.name, systemImage: "checkmark")
                        } else {
                            Text(member.name)
                        }
                    }
                }
                if folder.defaultAppID != nil {
                    Divider()
                    Button("取消默认打开（恢复单击展开）") {
                        store.setFolderDefaultApp(folderID: folder.id, appID: nil)
                    }
                }
            }

            Button {
                onRename()
            } label: {
                Label("重命名文件夹", systemImage: "pencil")
            }
            Divider()
            Button(role: .destructive) {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                    store.dissolveFolder(id: folder.id)
                }
            } label: {
                Label("解散文件夹", systemImage: "folder.badge.minus")
            }
        }
    }
}

struct DeepSeekPillButtonStyle: ButtonStyle {
    let isSelected: Bool
    let isHovering: Bool
    let isDropTargeted: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : (isDropTargeted ? 1.04 : 1.0))
            .animation(.spring(response: 0.14, dampingFraction: 0.8), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.14), value: isSelected)
    }
}

struct CategoryPillTab: View {
    let title: String
    var symbolName: String? = nil
    let isSelected: Bool
    let category: AppCategory?
    @ObservedObject var store: AppStore
    var dragCoordinator: DragCoordinator? = nil
    let onTap: () -> Void
    var onRename: (() -> Void)? = nil

    @StateObject private var hover = HoverState()
    @StateObject private var dropState = DropTargetState()

    private var isTargeted: Bool {
        if dropState.isTargeted { return true }
        if let cid = category?.id, dragCoordinator?.hoveredCategoryID == cid { return true }
        return false
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 5) {
                if let symbolName, !symbolName.isEmpty {
                    Image(systemName: symbolName)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(isSelected ? .white : .primary.opacity(hover.isHovering ? 0.92 : 0.72))
                }
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundColor(isSelected ? .white : .primary.opacity(hover.isHovering ? 0.98 : 0.85))
            .background(
                ZStack {
                    Capsule()
                        .fill(
                            isTargeted
                                ? Color.accentColor.opacity(0.45)
                                : (isSelected ? Color.accentColor : Color.primary.opacity(0.055))
                        )

                    if !isSelected && !isTargeted {
                        Capsule()
                            .fill(Color.primary.opacity(0.12))
                            .scaleEffect(x: hover.isHovering ? 1.0 : 0.0, y: 1.0, anchor: .center)
                            .opacity(hover.isHovering ? 1.0 : 0.0)
                            .animation(.easeOut(duration: 0.13), value: hover.isHovering)
                    }
                }
                .clipShape(Capsule())
            )
            .overlay(
                Capsule()
                    .stroke(
                        isTargeted
                            ? Color.accentColor
                            : (isSelected
                                ? Color.white.opacity(0.22)
                                : Color.primary.opacity(hover.isHovering ? 0.16 : 0.10)),
                        lineWidth: isTargeted ? 1.5 : 0.8
                    )
            )
        }
        .buttonStyle(DeepSeekPillButtonStyle(isSelected: isSelected, isHovering: hover.isHovering, isDropTargeted: isTargeted))
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        if let cid = category?.id {
                            dragCoordinator?.categoryFrames[cid] = geo.frame(in: .named("AppDeckRoot"))
                        }
                    }
                    .onChange(of: geo.frame(in: .named("AppDeckRoot"))) { frame in
                        if let cid = category?.id {
                            dragCoordinator?.categoryFrames[cid] = frame
                        }
                    }
            }
        )
        .onHover { hovering in
            hover.isHovering = hovering
        }
        .onDrop(of: [UTType.text], isTargeted: $dropState.isTargeted) { providers in
            guard let category, let provider = providers.first else { return false }
            let isMultiTag = NSEvent.modifierFlags.contains(.command)
            provider.loadObject(ofClass: NSString.self) { object, _ in
                if let appID = object as? String {
                    DispatchQueue.main.async {
                        store.assignApp(appID, to: category.id, exclusive: !isMultiTag)
                    }
                }
            }
            return true
        }
        .contextMenu {
            if let category {
                Button("重命名") {
                    onRename?()
                }
                Button("删除分类", role: .destructive) {
                    store.deleteCategory(id: category.id)
                }
            }
        }
    }
}

final class ChromeMenuButtonState: ObservableObject {
    @Published var isHovering = false
    @Published var isMenuOpen = false
    @Published var rippleScale: CGFloat = 0.65
    @Published var rippleOpacity: Double = 0.0
}

final class MenuAnchorHolder: ObservableObject {
    weak var view: NSView?
}

struct MenuAnchorNSView: NSViewRepresentable {
    let holder: MenuAnchorHolder

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            holder.view = view
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if holder.view !== nsView {
            DispatchQueue.main.async {
                holder.view = nsView
            }
        }
    }
}

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, systemImage: String? = nil, state: NSControl.StateValue = .off, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(invoke), keyEquivalent: "")
        self.target = self
        self.state = state
        if let systemImage, !systemImage.isEmpty {
            self.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil)
        }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func invoke() {
        handler()
    }
}

struct ChromeCircleButtonStyle: ButtonStyle {
    let isHovering: Bool
    let isMenuOpen: Bool

    func makeBody(configuration: Configuration) -> some View {
        let bgOpacity: Double = {
            if configuration.isPressed { return 0.18 }
            if isMenuOpen { return 0.14 }
            if isHovering { return 0.09 }
            return 0.0
        }()

        configuration.label
            .frame(width: 28, height: 28)
            .background(
                Circle()
                    .fill(Color.primary.opacity(bgOpacity))
            )
            .scaleEffect(configuration.isPressed ? 0.88 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isHovering)
            .animation(.easeOut(duration: 0.12), value: isMenuOpen)
            .animation(.spring(response: 0.18, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

struct ChromeWheelIcon: View {
    let size: CGFloat
    let color: Color

    var body: some View {
        ZStack {
            Circle()
                .fill(color)
                .frame(width: size, height: size)

            Circle()
                .frame(width: size * 0.54, height: size * 0.54)
                .blendMode(.destinationOut)

            ForEach(0..<3, id: \.self) { index in
                Rectangle()
                    .frame(width: size * 0.56, height: size * 0.115)
                    .offset(x: size * 0.28, y: -size * 0.21)
                    .rotationEffect(.degrees(Double(index) * 120.0))
                    .blendMode(.destinationOut)
            }

            Circle()
                .fill(color)
                .frame(width: size * 0.35, height: size * 0.35)
        }
        .compositingGroup()
        .frame(width: size, height: size)
    }
}

struct ChromeMoreMenuButton: View {
    @ObservedObject var ui: ContentUIState

    @StateObject private var state = ChromeMenuButtonState()

    var body: some View {
        Button {
            triggerRippleAndToggleMenu()
        } label: {
            let iconColor = Color.primary.opacity(state.isHovering || ui.isMoreMenuOpen ? 0.92 : 0.72)
            let isMorphed = ui.isMoreMenuOpen

            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(state.rippleOpacity), lineWidth: 1.5)
                    .frame(width: 28, height: 28)
                    .scaleEffect(state.rippleScale)

                Image(systemName: "ellipsis")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(iconColor)
                    .rotationEffect(.degrees(isMorphed ? 180 : 0))
                    .scaleEffect(isMorphed ? 0.45 : 1.0)
                    .opacity(isMorphed ? 0.0 : 1.0)

                ChromeWheelIcon(size: 16, color: iconColor)
                    .rotationEffect(.degrees(isMorphed ? 0 : -180))
                    .scaleEffect(isMorphed ? 1.0 : 0.45)
                    .opacity(isMorphed ? 1.0 : 0.0)
            }
            .animation(.spring(response: 0.26, dampingFraction: 0.78), value: isMorphed)
        }
        .buttonStyle(ChromeCircleButtonStyle(isHovering: state.isHovering, isMenuOpen: ui.isMoreMenuOpen))
        .onHover { hovering in
            state.isHovering = hovering
        }
        .help("更多选项与图标缓存")
    }

    private func triggerRippleAndToggleMenu() {
        state.rippleScale = 0.70
        state.rippleOpacity = 0.28
        withAnimation(.easeOut(duration: 0.26)) {
            state.rippleScale = 1.32
            state.rippleOpacity = 0.0
        }

        ui.isCmdPressed = NSEvent.modifierFlags.contains(.command)
        withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) {
            ui.isMoreMenuOpen.toggle()
        }
    }
}

struct MoreMenuRowButton: View {
    let title: String
    var systemImage: String? = nil
    var isChecked: Bool? = nil
    var trailingText: String? = nil
    var isShiftLayer: Bool = false
    let action: () -> Void

    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    if let isChecked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(isShiftLayer ? .orange : .accentColor)
                            .opacity(isChecked ? 1 : 0)
                    } else if let systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(hover.isHovering ? .primary : .secondary)
                    }
                }
                .frame(width: 16, alignment: .center)

                if isChecked != nil, let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(isShiftLayer ? .orange : (hover.isHovering ? .primary : .secondary))
                        .frame(width: 16, alignment: .center)
                }

                Text(title)
                    .font(.system(size: 13, weight: isShiftLayer ? .medium : .regular))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if let trailingText {
                    Text(trailingText)
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundColor(isShiftLayer ? .white : .secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(isShiftLayer ? Color.orange : Color.primary.opacity(0.09))
                        )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isShiftLayer
                            ? Color.orange.opacity(hover.isHovering ? 0.22 : 0.13)
                            : (hover.isHovering ? Color.accentColor.opacity(0.16) : Color.clear)
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            hover.isHovering = hovering
        }
    }
}

struct MoreMenuPopover: View {
    @ObservedObject var store: AppStore
    @ObservedObject var ui: ContentUIState

    private func closeMenu() {
        withAnimation(.spring(response: 0.18, dampingFraction: 0.88)) {
            ui.isMoreMenuOpen = false
            ui.showSizeOptionsInMenu = false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(store.cacheInfoText.isEmpty ? "图标缓存" : store.cacheInfoText)
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)

            Divider()
                .opacity(0.45)
                .padding(.vertical, 3)

            MoreMenuRowButton(title: "新建分类", systemImage: "folder.badge.plus") {
                closeMenu()
                ui.newCategoryName = ""
                ui.newCategorySymbol = "folder.fill"
                ui.showingNewCategorySheet = true
            }

            // Shift-layered smart merge row (hold ⌘ for 名称智能合并)
            ZStack {
                if ui.isCmdPressed {
                    MoreMenuRowButton(
                        title: "名称智能合并",
                        systemImage: "text.magnifyingglass",
                        isChecked: store.config.autoMergeByName,
                        trailingText: "Shift",
                        isShiftLayer: true
                    ) {
                        store.toggleAutoMergeByName()
                        closeMenu()
                    }
                    .id("shift-name-merge")
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.94)),
                        removal: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.94))
                    ))
                } else {
                    MoreMenuRowButton(
                        title: "图标智能合并",
                        systemImage: "square.stack.3d.up",
                        isChecked: store.config.autoMergeSameIcon,
                        trailingText: "⌘",
                        isShiftLayer: false
                    ) {
                        store.toggleAutoMergeSameIcon()
                        closeMenu()
                    }
                    .id("base-icon-merge")
                    .transition(.asymmetric(
                        insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.94)),
                        removal: .move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.94))
                    ))
                }
            }
            .clipped()
            .animation(.spring(response: 0.24, dampingFraction: 0.80), value: ui.isCmdPressed)

            if !store.config.folders.isEmpty {
                MoreMenuRowButton(title: "解散所有文件夹", systemImage: "folder.badge.minus") {
                    closeMenu()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                        store.dissolveAllFolders()
                    }
                }
            }

            MoreMenuRowButton(
                title: "图标大小",
                systemImage: "square.grid.3x3",
                trailingText: ui.showSizeOptionsInMenu ? "▾" : "▸"
            ) {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.84)) {
                    ui.showSizeOptionsInMenu.toggle()
                }
            }

            if ui.showSizeOptionsInMenu {
                HStack(spacing: 4) {
                    ForEach([("compact", "紧凑"), ("standard", "标准"), ("large", "大图标")], id: \.0) { key, label in
                        let selected = store.config.gridDensity == key
                        Button {
                            store.setGridDensity(key)
                            closeMenu()
                        } label: {
                            Text(label)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                .foregroundColor(selected ? .white : .primary.opacity(0.85))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(selected ? Color.accentColor : Color.primary.opacity(0.07))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            MoreMenuRowButton(title: "已隐藏应用 (\(store.count(for: .hidden)))", systemImage: "eye.slash") {
                store.selection = .hidden
                closeMenu()
            }

            Divider()
                .opacity(0.45)
                .padding(.vertical, 3)

            MoreMenuRowButton(title: "重新扫描应用", systemImage: "arrow.clockwise") {
                store.refreshApps()
                closeMenu()
            }

            MoreMenuRowButton(title: "清除并重建图标缓存", systemImage: "trash") {
                store.rebuildIconCache()
                ui.cacheVersion += 1
                closeMenu()
            }
        }
        .padding(7)
        .frame(width: 238)
        .background(
            VisualEffectBackground(material: .popover, blendingMode: .withinWindow)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.9)
                )
                .shadow(color: .black.opacity(0.28), radius: 20, y: 8)
        )
    }
}

final class ContentUIState: ObservableObject {
    @Published var showingNewCategorySheet = false
    @Published var newCategoryName = ""
    @Published var newCategorySymbol = "folder.fill"
    @Published var renamingCategory: AppCategory?
    @Published var renamingFolder: AppFolder?
    @Published var renameText = ""
    @Published var openFolderID: UUID?
    @Published var cacheVersion = 0
    @Published var isPresented = false
    @Published var isBatchPinMode = false
    @Published var isHoldingQuit = false
    @Published var holdQuitProgress: CGFloat = 0
    @Published var isFileDropTargeted = false
    @Published var isMoreMenuOpen = false
    @Published var isCmdPressed = false
    @Published var showSizeOptionsInMenu = false
}

final class PillsScrollState: ObservableObject {
    @Published var offset: CGFloat = 0
    @Published var contentWidth: CGFloat = 0
    @Published var containerWidth: CGFloat = 1160

    var maxOffset: CGFloat {
        max(0, contentWidth - containerWidth)
    }

    var canScrollLeft: Bool {
        offset > 2
    }

    var canScrollRight: Bool {
        maxOffset > 2 && offset < maxOffset - 2
    }

    func update(content: CGFloat? = nil, container: CGFloat? = nil) {
        DispatchQueue.main.async {
            if let content { self.contentWidth = content }
            if let container { self.containerWidth = container }
            let maxOff = self.maxOffset
            if self.offset > maxOff {
                self.offset = maxOff
            }
        }
    }

    func scrollLeft() {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            offset = 0
        }
    }

    func scrollRight() {
        withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
            offset = maxOffset
        }
    }
}

struct ContentView: View {
    @ObservedObject var store: AppStore
    @StateObject private var ui = ContentUIState()
    @StateObject private var pillsScroll = PillsScrollState()
    @StateObject private var dragCoordinator = DragCoordinator()

    private let symbolChoices = [
        "folder.fill", "hammer.fill", "briefcase.fill", "play.rectangle.fill",
        "paintbrush.fill", "bubble.left.and.bubble.right.fill", "gearshape.2.fill",
        "gamecontroller.fill", "book.fill", "terminal.fill", "globe", "music.note"
    ]

    private var iconSize: CGFloat {
        switch store.config.gridDensity {
        case "compact": return 62
        case "large": return 86
        default: return 74
        }
    }

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                )

            VStack(spacing: 0) {
                topSearchRow
                    .padding(.top, 18)
                    .padding(.horizontal, 24)
                    .padding(.bottom, store.searchSuggestions.isEmpty ? 12 : 8)

                if !store.searchSuggestions.isEmpty {
                    searchSuggestionsBar
                }

                Divider()
                    .opacity(0.45)

                categoryPillsBar
                    .padding(.vertical, 10)

                gridArea
            }

            if let openID = ui.openFolderID,
               let folder = store.config.folders.first(where: { $0.id == openID }) {
                folderOverlay(folder: folder)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }

            if ui.isMoreMenuOpen {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.spring(response: 0.18, dampingFraction: 0.88)) {
                            ui.isMoreMenuOpen = false
                        }
                    }
                    .zIndex(94)

                VStack {
                    HStack {
                        Spacer()
                        MoreMenuPopover(store: store, ui: ui)
                    }
                    Spacer()
                }
                .padding(.top, 56)
                .padding(.trailing, 24)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .topTrailing)),
                    removal: .opacity.combined(with: .scale(scale: 0.94, anchor: .topTrailing))
                ))
                .zIndex(95)
            }

            if ui.isHoldingQuit {
                holdQuitHUD
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    .zIndex(100)
            }

            if ui.isFileDropTargeted {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
                    .background(
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(Color.accentColor.opacity(0.08))
                    )
                    .overlay(
                        HStack(spacing: 8) {
                            Image(systemName: "plus.app.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.accentColor)
                            Text("松开即可添加应用到 AppDeck")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.primary)
                        }
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(
                            VisualEffectBackground(material: .popover, blendingMode: .withinWindow)
                                .clipShape(Capsule())
                                .shadow(color: .black.opacity(0.20), radius: 12, y: 4)
                        )
                    )
                    .zIndex(90)
            }

            if let dragging = dragCoordinator.draggingItem {
                AppIconView(item: dragging, size: iconSize, cacheVersion: ui.cacheVersion)
                    .scaleEffect(1.12)
                    .shadow(color: .black.opacity(0.32), radius: 14, y: 6)
                    .position(dragCoordinator.dragLocation)
                    .allowsHitTesting(false)
                    .zIndex(200)
            }
        }
        .coordinateSpace(name: "AppDeckRoot")
        .onDrop(of: [UTType.fileURL], isTargeted: $ui.isFileDropTargeted) { providers in
            handleDroppedFiles(providers)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .scaleEffect(ui.isPresented ? 1.0 : 0.90)
        .offset(y: ui.isPresented ? 0 : 18)
        .opacity(ui.isPresented ? 1.0 : 0.0)
        .onReceive(NotificationCenter.default.publisher(for: .appDeckWillShow)) { _ in
            store.updateCacheStats()
            store.refreshRecentSnapshot()
            withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                ui.isPresented = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .appDeckWillHide)) { _ in
            ui.openFolderID = nil
            ui.isBatchPinMode = false
            ui.isMoreMenuOpen = false
            ui.isCmdPressed = false
            ui.isHoldingQuit = false
            ui.holdQuitProgress = 0
            dragCoordinator.exitJiggleMode()
            withAnimation(.easeIn(duration: 0.16)) {
                ui.isPresented = false
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .appDeckCmdKeyChanged)) { notif in
            let pressed = (notif.userInfo?["pressed"] as? Bool) ?? false
            withAnimation(.spring(response: 0.24, dampingFraction: 0.80)) {
                ui.isCmdPressed = pressed
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .appDeckSwipeTab)) { notif in
            guard ui.openFolderID == nil,
                  !ui.isMoreMenuOpen,
                  !ui.showingNewCategorySheet,
                  ui.renamingCategory == nil,
                  ui.renamingFolder == nil,
                  let delta = notif.userInfo?["delta"] as? Int else { return }
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                store.switchTab(by: delta)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .appDeckHoldQuitChanged)) { notif in
            let holding = (notif.userInfo?["holding"] as? Bool) ?? false
            let duration = (notif.userInfo?["duration"] as? TimeInterval) ?? 0.85
            if holding {
                ui.holdQuitProgress = 0
                withAnimation(.easeOut(duration: 0.12)) {
                    ui.isHoldingQuit = true
                }
                withAnimation(.linear(duration: duration)) {
                    ui.holdQuitProgress = 1.0
                }
            } else {
                withAnimation(.easeOut(duration: 0.12)) {
                    ui.isHoldingQuit = false
                    ui.holdQuitProgress = 0
                }
            }
        }
        .onChange(of: store.selection) { newSel in
            if newSel != .all {
                ui.isBatchPinMode = false
            }
        }
        .sheet(isPresented: $ui.showingNewCategorySheet) {
            categoryEditorSheet(
                title: "新建分类",
                confirmTitle: "创建",
                name: $ui.newCategoryName,
                symbol: $ui.newCategorySymbol,
                showSymbolPicker: true
            ) {
                store.createCategory(name: ui.newCategoryName, symbolName: ui.newCategorySymbol)
                ui.newCategoryName = ""
                ui.showingNewCategorySheet = false
            } onCancel: {
                ui.showingNewCategorySheet = false
            }
        }
        .sheet(item: $ui.renamingCategory) { cat in
            categoryEditorSheet(
                title: "重命名分类",
                confirmTitle: "保存",
                name: $ui.renameText,
                symbol: .constant(cat.symbolName),
                showSymbolPicker: false
            ) {
                store.renameCategory(id: cat.id, to: ui.renameText)
                ui.renamingCategory = nil
            } onCancel: {
                ui.renamingCategory = nil
            }
        }
        .sheet(item: $ui.renamingFolder) { folder in
            categoryEditorSheet(
                title: "重命名文件夹",
                confirmTitle: "保存",
                name: $ui.renameText,
                symbol: .constant("folder.fill"),
                showSymbolPicker: false
            ) {
                store.renameFolder(id: folder.id, to: ui.renameText)
                ui.renamingFolder = nil
            } onCancel: {
                ui.renamingFolder = nil
            }
        }
    }

    private func handleDroppedFiles(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !fileProviders.isEmpty else { return false }
        let group = DispatchGroup()
        var urls: [URL] = []
        let lock = NSLock()

        for provider in fileProviders {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data,
                   let url = URL(dataRepresentation: data, relativeTo: nil) {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                } else if let url = item as? URL {
                    lock.lock()
                    urls.append(url)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            if !urls.isEmpty {
                _ = store.importDroppedURLs(urls)
            }
        }
        return true
    }

    private var holdQuitHUD: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "power")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.red)
                Text("继续长按 ⌘Q 退出 AppDeck")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.primary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.12))
                    Capsule()
                        .fill(Color.red.opacity(0.85))
                        .frame(width: geo.size.width * ui.holdQuitProgress)
                }
            }
            .frame(width: 190, height: 4)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(
            VisualEffectBackground(material: .popover, blendingMode: .withinWindow)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.22), radius: 16, y: 6)
        )
    }

    private func folderOverlay(folder: AppFolder) -> some View {
        let members = store.folderMembers(for: folder.id)
        return ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture {
                    withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                        ui.openFolderID = nil
                    }
                }

            VStack(spacing: 14) {
                HStack {
                    Text(folder.name)
                        .font(.system(size: 18, weight: .semibold))
                    Text("(\(members.count))")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)

                    Spacer()

                    Button("重命名") {
                        ui.renameText = folder.name
                        ui.renamingFolder = folder
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("解散") {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                            ui.openFolderID = nil
                            store.dissolveFolder(id: folder.id)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 6)

                ScrollView {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: min(max(members.count, 2), 5)),
                        spacing: 10
                    ) {
                        ForEach(members) { item in
                            AppGridCell(
                                item: item,
                                iconSize: iconSize,
                                cacheVersion: ui.cacheVersion,
                                store: store,
                                dragCoordinator: dragCoordinator,
                                folderContextID: folder.id
                            )
                        }
                    }
                    .padding(6)
                }
                .frame(maxHeight: 340)
            }
            .padding(22)
            .frame(width: min(max(CGFloat(members.count) * 130 + 60, 360), 680))
            .background(
                VisualEffectBackground(material: .popover, blendingMode: .withinWindow)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.32), radius: 26, y: 10)
            )
        }
    }

    private var topSearchRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "app.badge")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(.primary.opacity(0.8))

            if !store.searchTokens.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.searchTokens, id: \.self) { token in
                            HStack(spacing: 4) {
                                Text(token)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                Button {
                                    withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                                        store.removeSearchToken(token)
                                    }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("删除「\(token)」")
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                Capsule()
                                    .fill(Color.accentColor.opacity(0.18))
                            )
                            .overlay(
                                Capsule()
                                    .stroke(Color.accentColor.opacity(0.42), lineWidth: 0.9)
                            )
                            .transition(.scale(scale: 0.85).combined(with: .opacity))
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxWidth: 380, maxHeight: 28)
            }

            ZStack(alignment: .leading) {
                if !store.inlineGhostSuffix.isEmpty {
                    HStack(spacing: 0) {
                        Text(store.searchText)
                            .font(.system(size: 20, weight: .regular))
                            .opacity(0)
                        Text(store.inlineGhostSuffix)
                            .font(.system(size: 20, weight: .regular))
                            .foregroundColor(.secondary.opacity(0.55))
                            .lineLimit(1)
                    }
                    .padding(.leading, 2)
                    .allowsHitTesting(false)
                }

                NativeSearchField(
                    text: $store.searchText,
                    placeholder: store.searchTokens.isEmpty
                        ? "聚焦搜索"
                        : "⏎ 打开",
                    onSubmit: {
                        let trimmed = store.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty {
                            let tokenTitle = store.inlineCompletionMatch?.name
                                ?? store.searchSuggestions.first?.title
                                ?? trimmed
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                                store.addSearchToken(tokenTitle)
                            }
                        } else if !store.searchTokens.isEmpty, let first = store.visibleApps.first {
                            store.launch(first)
                        }
                    },
                    onCancel: {
                        if dragCoordinator.isJiggleMode {
                            dragCoordinator.exitJiggleMode()
                        } else if ui.isMoreMenuOpen {
                            withAnimation(.spring(response: 0.18, dampingFraction: 0.88)) {
                                ui.isMoreMenuOpen = false
                            }
                        } else if ui.openFolderID != nil {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.88)) {
                                ui.openFolderID = nil
                            }
                        } else if store.hasActiveSearch {
                            withAnimation(.easeOut(duration: 0.15)) {
                                store.clearSearch()
                            }
                        } else {
                            NotificationCenter.default.post(name: .appDeckRequestDismiss, object: nil)
                        }
                    },
                    onTab: {
                        if let first = store.searchSuggestions.first {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                                store.addSearchToken(first.title)
                            }
                        }
                    },
                    onDeleteWhenEmpty: {
                        if let last = store.searchTokens.last {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                                store.removeSearchToken(last)
                            }
                        }
                    }
                )
            }
            .frame(height: 24)

            if dragCoordinator.isJiggleMode {
                Button {
                    dragCoordinator.exitJiggleMode()
                } label: {
                    Text("完成整理")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.accentColor))
                }
                .buttonStyle(.plain)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
            }

            if store.hasActiveSearch {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        store.clearSearch()
                    }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                        .font(.system(size: 13))
                }
                .buttonStyle(.plain)
            }

            if store.selection == .all {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        ui.isBatchPinMode.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: ui.isBatchPinMode ? "checkmark" : "star.square.on.square")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(ui.isBatchPinMode ? "完成 (\(store.count(for: .pinned)))" : "批量设常用")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .foregroundColor(ui.isBatchPinMode ? .white : .primary.opacity(0.85))
                    .background(
                        Capsule()
                            .fill(ui.isBatchPinMode ? Color.orange : Color.primary.opacity(0.08))
                    )
                }
                .buttonStyle(.plain)
                .help(ui.isBatchPinMode ? "退出批量勾选模式" : "进入批量勾选常用软件模式")
            }

            if store.selection == .hidden {
                Button("返回") {
                    store.selection = .all
                }
                .font(.system(size: 12))
                .buttonStyle(.link)
            }

            moreMenu
        }
    }

    private var searchSuggestionsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.accentColor)

                ForEach(store.searchSuggestions) { suggestion in
                    Button {
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.82)) {
                            store.addSearchToken(suggestion.title)
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: suggestion.isGroup ? "square.stack.3d.up" : "plus")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(.accentColor)
                            Text(suggestion.title)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            if suggestion.isGroup {
                                Text("\(suggestion.matchCount)")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Capsule().fill(Color.accentColor.opacity(0.85)))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.065))
                        )
                        .overlay(
                            Capsule()
                                .stroke(Color.primary.opacity(0.12), lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 10)
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    private var moreMenu: some View {
        ChromeMoreMenuButton(ui: ui)
    }

    private var categoryPillsBar: some View {
        GeometryReader { outer in
            let outerW = outer.size.width
            ZStack(alignment: .leading) {
                HStack(spacing: 7) {
                    CategoryPillTab(
                        title: "常用",
                        symbolName: "star.fill",
                        isSelected: store.selection == .pinned,
                        category: nil,
                        store: store
                    ) {
                        store.selection = .pinned
                    }

                    CategoryPillTab(
                        title: "全部",
                        symbolName: "square.grid.2x2",
                        isSelected: store.selection == .all,
                        category: nil,
                        store: store
                    ) {
                        store.selection = .all
                    }

                    ForEach(store.config.categories) { category in
                        CategoryPillTab(
                            title: category.name,
                            symbolName: category.symbolName,
                            isSelected: store.selection == .category(category.id),
                            category: category,
                            store: store,
                            dragCoordinator: dragCoordinator,
                            onTap: {
                                store.selection = .category(category.id)
                            },
                            onRename: {
                                ui.renameText = category.name
                                ui.renamingCategory = category
                            }
                        )
                    }

                    CategoryPillTab(
                        title: "未分类",
                        symbolName: "tray",
                        isSelected: store.selection == .uncategorized,
                        category: nil,
                        store: store
                    ) {
                        store.selection = .uncategorized
                    }

                    Button {
                        ui.newCategoryName = ""
                        ui.newCategorySymbol = "folder.fill"
                        ui.showingNewCategorySheet = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6.5)
                            .foregroundColor(.secondary)
                            .background(
                                Capsule()
                                    .fill(Color.primary.opacity(0.055))
                            )
                            .overlay(
                                Capsule()
                                    .stroke(Color.primary.opacity(0.10), lineWidth: 0.8)
                            )
                    }
                    .buttonStyle(DeepSeekPillButtonStyle(isSelected: false, isHovering: false, isDropTargeted: false))
                    .help("新建分类")
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 6)
                .fixedSize(horizontal: true, vertical: false)
                .background(
                    GeometryReader { inner in
                        Color.clear
                            .onAppear { pillsScroll.update(content: inner.size.width, container: outerW) }
                            .onChange(of: inner.size.width) { w in pillsScroll.update(content: w, container: outerW) }
                            .onChange(of: outerW) { w in pillsScroll.update(container: w) }
                    }
                )
                .offset(x: -pillsScroll.offset)
                .animation(.spring(response: 0.38, dampingFraction: 0.84), value: pillsScroll.offset)
            }
            .frame(width: outerW, height: 42, alignment: .leading)
            .clipped()
            .overlay(
                HStack {
                    if pillsScroll.canScrollLeft {
                        Button {
                            pillsScroll.scrollLeft()
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.primary.opacity(0.88))
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(.regularMaterial))
                                .overlay(Circle().stroke(Color.primary.opacity(0.14), lineWidth: 0.8))
                                .shadow(color: .black.opacity(0.14), radius: 5, y: 1)
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            if hovering { pillsScroll.scrollLeft() }
                        }
                        .padding(.leading, 8)
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    }

                    Spacer()

                    if pillsScroll.canScrollRight {
                        Button {
                            pillsScroll.scrollRight()
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.primary.opacity(0.88))
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(.regularMaterial))
                                .overlay(Circle().stroke(Color.primary.opacity(0.14), lineWidth: 0.8))
                                .shadow(color: .black.opacity(0.14), radius: 5, y: 1)
                        }
                        .buttonStyle(.plain)
                        .onHover { hovering in
                            if hovering { pillsScroll.scrollRight() }
                        }
                        .padding(.trailing, 8)
                        .transition(.opacity.combined(with: .scale(scale: 0.85)))
                    }
                }
            )
        }
        .frame(height: 42)
    }

    private var gridArea: some View {
        let entries = store.visibleGridEntries
        let showRecentBar = !store.hasActiveSearch
            && (store.selection == .all || store.selection == .pinned)
        let recent = showRecentBar ? store.recentApps : []
        let activeQueryLabel = (store.searchTokens + (store.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : [store.searchText.trimmingCharacters(in: .whitespacesAndNewlines)])).joined(separator: " + ")
        return Group {
            if entries.isEmpty && recent.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 34))
                        .foregroundColor(.secondary.opacity(0.45))
                    Text(!store.hasActiveSearch ? (store.selection == .pinned ? "「常用」暂无应用，可在「全部」里右键软件选「设为常用置顶」" : "当前分类暂无应用，可从「全部」拖拽图标到上方分类标签") : "没有找到匹配「\(activeQueryLabel)」的应用")
                        .font(.system(size: 12.5))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        if !recent.isEmpty {
                            VStack(spacing: 8) {
                                LazyVGrid(
                                    columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7),
                                    spacing: 6
                                ) {
                                    ForEach(recent) { item in
                                        AppGridCell(
                                            item: item,
                                            iconSize: iconSize,
                                            cacheVersion: ui.cacheVersion,
                                            store: store,
                                            dragCoordinator: dragCoordinator,
                                            isBatchPinMode: ui.isBatchPinMode
                                        )
                                    }
                                }

                                Divider()
                                    .opacity(0.45)
                            }
                        }

                        if !entries.isEmpty {
                            LazyVGrid(
                                columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7),
                                spacing: 6
                            ) {
                                ForEach(entries) { entry in
                                    switch entry {
                                    case .app(let item):
                                        AppGridCell(
                                            item: item,
                                            iconSize: iconSize,
                                            cacheVersion: ui.cacheVersion,
                                            store: store,
                                            dragCoordinator: dragCoordinator,
                                            isBatchPinMode: ui.isBatchPinMode
                                        )
                                        .transition(.asymmetric(
                                            insertion: .scale(scale: 0.72).combined(with: .opacity),
                                            removal: .identity
                                        ))
                                    case .folder(let folder, let members, let coverItem):
                                        FolderGridCell(
                                            folder: folder,
                                            members: members,
                                            coverItem: coverItem,
                                            iconSize: iconSize,
                                            cacheVersion: ui.cacheVersion,
                                            store: store,
                                            dragCoordinator: dragCoordinator,
                                            isBatchPinMode: ui.isBatchPinMode,
                                            onOpen: {
                                                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                                                    ui.openFolderID = folder.id
                                                }
                                            },
                                            onRename: {
                                                ui.renameText = folder.name
                                                ui.renamingFolder = folder
                                            }
                                        )
                                        .transition(.asymmetric(
                                            insertion: .scale(scale: 0.72).combined(with: .opacity),
                                            removal: .identity
                                        ))
                                    }
                                }
                            }
                            .animation(.spring(response: 0.34, dampingFraction: 0.76), value: entries.map(\.id))
                        } else if store.selection == .pinned {
                            Text("「常用」暂无固定应用，可在「全部」里中键或三指轻点图标置顶")
                                .font(.system(size: 12.5))
                                .foregroundColor(.secondary)
                                .padding(.top, 36)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 2)
                    .padding(.bottom, 14)
                }
            }
        }
    }

    private func categoryEditorSheet(
        title: String,
        confirmTitle: String,
        name: Binding<String>,
        symbol: Binding<String>,
        showSymbolPicker: Bool,
        onConfirm: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.headline)

            TextField("名称", text: name)
                .textFieldStyle(.roundedBorder)
                .onSubmit {
                    onConfirm()
                }

            if showSymbolPicker {
                Text("选择图标")
                    .font(.caption)
                    .foregroundColor(.secondary)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
                    ForEach(symbolChoices, id: \.self) { sym in
                        Button {
                            symbol.wrappedValue = sym
                        } label: {
                            Image(systemName: sym)
                                .font(.system(size: 16))
                                .frame(width: 34, height: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(symbol.wrappedValue == sym ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.1))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(symbol.wrappedValue == sym ? Color.accentColor : Color.clear, lineWidth: 1.5)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                Button(confirmTitle, action: onConfirm)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 320)
    }
}

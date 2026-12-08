import AppKit
import SwiftUI

/// The tag on the desk: everything about the selected thing, beside it, in rows: the thing's name on top, where it
/// is and the actions at the bottom.
struct TagView: View {
    @EnvironmentObject var model: AppModel
    @Binding var selection: DeskSelection?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch selection {
            case let .item(id):
                if let i = model.config.items.firstIndex(where: { $0.id == id }) { ItemTag(item: $model.config.items[i], selection: $selection) }
            case let .tile(id):
                if let i = model.config.tiles.firstIndex(where: { $0.id == id }) { TileTag(tile: $model.config.tiles[i], selection: $selection) }
            case let .widget(id):
                if let w = model.placedWidgets.first(where: { $0.id == id }) { WidgetTag(widget: w, selection: $selection) }
            default:
                EmptyView()
            }
        }
        .padding(.top, 12).padding(.bottom, 2).padding(.horizontal, 8)
    }
}

/// The tag's bottom line for whatever is selected. It sits under the rows, outside their scroll, so Duplicate and
/// Remove stay in sight on a short screen.
struct TagActions: View {
    @EnvironmentObject var model: AppModel
    @Binding var selection: DeskSelection?

    var body: some View {
        Group {
            switch selection {
            case let .item(id):
                if let item = model.config.items.first(where: { $0.id == id }) {
                    TagFoot(x: item.x, y: item.y, duplicate: { selection = model.duplicateItem(id).map { .item($0) } }) {
                        withAnimation(Look.panel) { selection = nil; model.config.items.removeAll { $0.id == id } }
                    }
                }
            case let .tile(id):
                if let tile = model.config.tiles.first(where: { $0.id == id }) {
                    TagFoot(x: tile.x, y: tile.y, duplicate: { selection = model.duplicateTile(id).map { .tile($0) } }) {
                        withAnimation(Look.panel) { selection = nil; model.config.tiles.removeAll { $0.id == id } }
                    }
                }
            case let .widget(id):
                if let widget = model.placedWidgets.first(where: { $0.id == id }) {
                    TagFoot(x: widget.frame.minX, y: widget.frame.minY, duplicate: nil) {
                        withAnimation(Look.panel) { model.applyWidget(.remove(id: widget.id)); selection = nil }
                    }
                }
            default:
                EmptyView()
            }
        }
        .padding(.horizontal, 8).padding(.bottom, 12)
    }
}

/// The tag's top line: the thing's name, and a close mark.
private struct TagHead: View {
    var title: String
    @Binding var selection: DeskSelection?
    var body: some View {
        HStack {
            Heading(title)
            Spacer()
            WordButton("Done", weight: .regular) { withAnimation(Look.panel) { selection = nil } }.font(.system(size: 11))
        }
        .padding(.horizontal, 8).padding(.bottom, 6)
    }
}

/// The tag's bottom line: where the thing is (heavy figures), and what can be done to it.
private struct TagFoot: View {
    var x: Double, y: Double
    var duplicate: (() -> Void)?
    var remove: () -> Void
    var body: some View {
        VStack(spacing: 8) {
            Rectangle().fill(Look.line).frame(height: 0.5)
            HStack(spacing: 14) {
                Text("\(Int(x)), \(Int(y))").font(.system(size: 11).monospacedDigit()).foregroundStyle(Look.dim).lineLimit(1)
                    .help("Where it is on the screen, in points from the top left")
                Spacer(minLength: 0)
                if let duplicate { WordButton("Duplicate", weight: .regular, action: duplicate).fixedSize() }
                WordButton("Remove", weight: .regular, destructive: true, action: remove).fixedSize()
            }
            .padding(.horizontal, 8)
        }
        .padding(.top, 6)
    }
}

/// A one-line text field drawn as words over a hairline.
struct LineField: View {
    var placeholder: String
    @Binding var text: String
    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .textFieldStyle(.plain).font(Look.text).lineLimit(1...3)
            .padding(.vertical, 6)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.22)).frame(height: 1) }
            .padding(.horizontal, 8)
    }
}

struct ItemTag: View {
    @EnvironmentObject var model: AppModel
    @Binding var item: DeskItem
    @Binding var selection: DeskSelection?

    var body: some View {
        TagHead(title: DeskItem.title(item.kind), selection: $selection)
        switch item.kind {
        case .text:
            LineField(placeholder: "Your words", text: $item.text)
            words
        case .clock:
            words
            Toggle("Seconds", isOn: $item.seconds)
            Toggle("24-hour", isOn: $item.hours24)
            Toggle("Date under it", isOn: $item.showDate)
        case .picture, .video, .sticker:
            HStack {
                WordButton(item.kind == .video ? "Choose another video" : item.kind == .sticker ? "Cut out another photo" : "Choose another picture",
                           weight: .regular) { model.replaceItemFile(item.id) }
                Spacer()
            }
            .padding(.horizontal, 8).frame(height: Look.row)
            ValueRow(title: "Frame", value: $item.pictureFrame, choices: DeskItem.PictureFrame.allCases.map { ($0, DeskItem.pictureFrameName($0)) })
            Toggle("Black and white", isOn: $item.mono)
            if item.kind != .sticker { HairlineSlider(title: "Corners", value: $item.corner, range: 0...80, text: "\(Int(item.corner))") }
        case .calendar:
            LineField(placeholder: "Under the dates", text: $item.text)
        case .nowPlaying:
            Text("Shows what plays in Spotify or Music.").font(Look.text).foregroundStyle(Look.dim).padding(.horizontal, 8).frame(height: Look.row)
        }
        if item.kind != .picture && item.kind != .video && item.kind != .sticker {
            ValueRow(title: "Behind", value: $item.backdrop, choices: [(.none, "Nothing"), (.card, "Card"), (.glass, "Glass")])
        }
        HairlineSlider(title: "Opacity", value: $item.opacity, range: 0.15...1, text: "\(Int(item.opacity * 100))")
    }

    /// Everything about how words and clocks look.
    @ViewBuilder private var words: some View {
        Heading("Font").padding(.horizontal, 8).padding(.top, 4)
        FontGrid(selected: $item.font)
        HairlineSlider(title: "Size", value: $item.fontSize, range: 12...240, text: "\(Int(item.fontSize))")
        HairlineSlider(title: "Spacing", value: $item.tracking, range: 0...0.5, text: "\(Int(item.tracking * 100))")
        Heading("Colour").padding(.horizontal, 8).padding(.top, 4)
        HStack(spacing: 10) {
            ForEach([DeskItem.Ink.white, .black, .silver], id: \.self) { ink in
                Button { item.ink = ink } label: { InkDot(ink: ink, selected: item.ink == ink) }.buttonStyle(.plain).help(DeskItem.inkName(ink))
            }
            Button {
                ColourPanel.shared.open(Color(hex: item.inkHex) ?? .white) { c in item.inkHex = c.hexString; item.ink = .custom }
            } label: {
                Circle().strokeBorder(DeskItemView.silver, lineWidth: 1.5)
                    .overlay {
                        if item.ink == .custom { Circle().fill(Color(hex: item.inkHex) ?? .white).padding(3.5) }
                        else { Image(systemName: "plus").font(.system(size: 8, weight: .bold)).foregroundStyle(.white) }
                    }
                    .frame(width: 16, height: 16)
                    .overlay(alignment: .bottom) { Rectangle().fill(Color.white).frame(width: 14, height: 1).offset(y: 6).opacity(item.ink == .custom ? 1 : 0) }
                    .frame(width: 22, height: Look.row).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Any colour")
            Spacer()
        }
        .padding(.horizontal, 8).frame(height: Look.row)
        Heading("Frame").padding(.horizontal, 8).padding(.top, 4)
        SwatchRow(values: DeskItem.Frame.allCases, selected: $item.frameStyle, size: CGSize(width: 34, height: 26)) { f in
            FrameSwatch(frame: f).help(DeskItem.frameName(f))
        }
        ValueRow(title: "Align", value: $item.align, choices: [(.leading, "Left"), (.center, "Centre"), (.trailing, "Right")])
        Toggle("Capitals", isOn: $item.uppercase)
        Toggle("Glow", isOn: $item.glow)
    }
}

/// The fonts by name, each name set in its own face; the chosen one white and underlined.
private struct FontGrid: View {
    @Binding var selected: DeskItem.Font
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .leading), count: 3), alignment: .leading, spacing: 2) {
            ForEach(DeskItem.Font.allCases, id: \.self) { f in
                Button { selected = f } label: {
                    Text(DeskItem.fontName(f)).font(DeskItem.swiftUIFont(f, size: 13)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(.white.opacity(f == selected ? 1 : 0.6))
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.white).frame(height: 1).offset(y: 2).opacity(f == selected ? 1 : 0) }
                        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 8)
    }
}

/// A colour to pick: a dot of it, underlined when chosen.
private struct InkDot: View {
    var ink: DeskItem.Ink
    var selected: Bool
    var body: some View {
        Group {
            switch ink {
            case .white: Circle().fill(Color.white)
            case .black: Circle().fill(Color.black).overlay(Circle().strokeBorder(Color.white.opacity(0.6), lineWidth: 1))
            case .silver: Circle().fill(DeskItemView.silver)
            case .custom: Circle().fill(Color.gray)
            }
        }
        .frame(width: 16, height: 16)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.white).frame(width: 14, height: 1).offset(y: 6).opacity(selected ? 1 : 0) }
        .frame(width: 22, height: Look.row)
        .contentShape(Rectangle())
    }
}

/// A frame to pick, drawn as a little frame.
private struct FrameSwatch: View {
    var frame: DeskItem.Frame
    var body: some View {
        let w: CGFloat = 26, h: CGFloat = 18
        ZStack {
            switch frame {
            case .none: Text("None").font(.system(size: 10)).foregroundStyle(.white).fixedSize()
            case .line: Rectangle().strokeBorder(Color.white, lineWidth: 1)
            case .double: ZStack { Rectangle().strokeBorder(Color.white, lineWidth: 1); Rectangle().strokeBorder(Color.white, lineWidth: 0.6).padding(3) }
            case .rounded: RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.white, lineWidth: 1)
            case .pill: Capsule().strokeBorder(Color.white, lineWidth: 1)
            case .corners: CornerMarks(length: 5).stroke(Color.white, lineWidth: 1).padding(1)
            case .label: Rectangle().fill(Color.white).overlay(Rectangle().strokeBorder(style: StrokeStyle(lineWidth: 0.6, dash: [1.5, 1.2])).foregroundStyle(.black.opacity(0.5)).padding(2.5))
            }
        }
        .frame(width: w, height: h)
    }
}

struct TileTag: View {
    @EnvironmentObject var model: AppModel
    @Binding var tile: TileCard
    @Binding var selection: DeskSelection?

    var body: some View {
        TagHead(title: tile.name.isEmpty ? "Changing pictures" : tile.name, selection: $selection)
        let pics = Catalog.tilePictures(tile.pictures)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(pics.prefix(24).enumerated()), id: \.offset) { _, url in
                    PhotoFill(image: Thumbs.image(url, 120)).frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
            .padding(.horizontal, 8)
        }
        .frame(height: 44)
        HStack(spacing: 14) {
            WordButton("Add pictures", weight: .regular) { model.addPictures(toTile: tile.id) }
            Menu {
                ForEach(model.manifest.sets) { s in Button(s.title) { tile.pictures = ["set:\(s.id)"] } }
            } label: { Text("Ready sets").font(.system(size: 13)) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            Spacer()
        }
        .padding(.horizontal, 8).frame(height: Look.row)
        HairlineSlider(title: "Speed", value: $tile.interval, range: 0.1...1.5, text: String(format: "%.2f", tile.interval))
        ValueRow(title: "Flash", value: Binding(get: { tile.flash == 0 ? "off" : tile.flashColor }, set: { v in
            if v == "off" { tile.flash = 0 } else { tile.flashColor = v; if tile.flash == 0 { tile.flash = 0.75 } }
        }), choices: [("black", "Black"), ("white", "White"), ("off", "Off")])
        HairlineSlider(title: "Size", value: $tile.size, range: 60...600, text: "\(Int(tile.size))")
        HairlineSlider(title: "Corners", value: $tile.corner, range: 0...60, text: "\(Int(tile.corner))")
    }
}

struct WidgetTag: View {
    @EnvironmentObject var model: AppModel
    var widget: DesktopWidgets.Placed
    @Binding var selection: DeskSelection?

    var body: some View {
        TagHead(title: widget.isOurs ? DeskNames.widget(widget.kind) : "\(DeskNames.app(widget.extensionID)) widget", selection: $selection)
        if !widget.isOurs {
            Text("A macOS widget from another app. Move or remove it on the desktop itself.")
                .font(Look.text).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8)
        } else {
            switch widget.kind {
            case "vitrina.label":
                LineField(placeholder: "Wordmark", text: $model.config.labelText)
                LineField(placeholder: "Line under it (the month if empty)", text: $model.config.labelLine)
            case "vitrina.clock":
                LineField(placeholder: "Wordmark", text: $model.config.labelText)
            case "vitrina.nowplaying":
                EmptyView()
            default:
                if widget.kind.hasPrefix("vitrina.picture.") {
                    HStack { WordButton("Choose another picture", weight: .regular) { model.replacePicture(forWidgetKind: widget.kind) }; Spacer() }
                        .padding(.horizontal, 8).frame(height: Look.row)
                }
            }
            if widget.kind != "vitrina.clock" {
                let sizes = widget.kind == "vitrina.label" ? [2] : (widget.kind == "vitrina.nowplaying" ? [1, 2] : [1, 2, 3])
                ValueRow(title: "Size", value: Binding(get: { widget.family }, set: { model.resizeWidget(widget, family: $0) }),
                         choices: sizes.map { ($0, DeskNames.family($0)) })
            }
            Text("A macOS widget: it sits in Notification Center's layer and can't move by itself.")
                .font(.system(size: 11)).foregroundStyle(Look.dim).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8).padding(.top, 4)
        }
    }
}

/// macOS's own colour panel, reporting each change to whoever opened it last.
final class ColourPanel: NSObject {
    static let shared = ColourPanel()
    private var onChange: ((Color) -> Void)?
    func open(_ current: Color, onChange: @escaping (Color) -> Void) {
        self.onChange = onChange
        let p = NSColorPanel.shared
        p.showsAlpha = false
        p.color = NSColor(current)
        p.setTarget(self)
        p.setAction(#selector(changed(_:)))
        p.orderFront(nil)
    }
    @objc private func changed(_ panel: NSColorPanel) { onChange?(Color(nsColor: panel.color)) }
}

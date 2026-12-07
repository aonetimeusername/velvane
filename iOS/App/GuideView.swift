import SwiftUI

/// System labels exactly as iOS 27 writes them, in the phone's language, so every step names the button the
/// person actually sees (checked against the iOS 27 simulator strings: SpringBoardHome, PosterBoard, PosterKit,
/// WallpaperSettings, PhotosUI).
struct SystemLabels {
    let settings, wallpaper, addNew, photos, recents, add, pair, edit, addPage, addWidget, removeApp, removeHome, editPages, done: String
    let appLibrary, customize, lockScreen, addWidgets, photosEdit, makeKeyPhoto: String

    static let en = SystemLabels(settings: "Settings", wallpaper: "Wallpaper", addNew: "Add New Wallpaper", photos: "Photos", recents: "Recents",
                                 add: "Add", pair: "Set as Wallpaper Pair", edit: "Edit", addPage: "Add Page", addWidget: "Add Widget",
                                 removeApp: "Remove App", removeHome: "Remove from Home Screen", editPages: "Edit Pages", done: "Done",
                                 appLibrary: "App Library", customize: "Customize", lockScreen: "Lock Screen", addWidgets: "Add Widgets",
                                 photosEdit: "Edit", makeKeyPhoto: "Make Key Photo")
    static let ru = SystemLabels(settings: "Настройки", wallpaper: "Обои", addNew: "Добавить новые обои", photos: "Фото", recents: "Недавние",
                                 add: "Добавить", pair: "Сделать парой обоев", edit: "+", addPage: "Добавить страницу", addWidget: "Добавить виджет",
                                 removeApp: "Удалить приложение", removeHome: "Удалить с экрана «Домой»", editPages: "Изменить страницы", done: "Готово",
                                 appLibrary: "Библиотека приложений", customize: "Настроить", lockScreen: "Экран блокировки", addWidgets: "Добавить виджеты",
                                 photosEdit: "Править", makeKeyPhoto: "Сделать фото титульным")
    static var current: SystemLabels { (Locale.preferredLanguages.first ?? "en").hasPrefix("ru") ? .ru : .en }
}

struct GuideView: View {
    var body: some View {
        let t = SystemLabels.current
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Set up").font(Look.title(40))
                    Text("iOS doesn't let apps change your wallpaper or hide icons, so the last steps are yours. Two minutes.")
                        .font(.subheadline).foregroundStyle(Look.dim)
                    StepCard(number: 1, title: "Live wallpaper", steps: [
                        "Save a wallpaper from the Wallpapers tab, or make one from your video.",
                        "\(t.settings) → \(t.wallpaper) → \(t.addNew) → \(t.photos), and pick the newest photo in \(t.recents).",
                        "Make sure the Live Photo button at the bottom left is on (not crossed out).",
                        "\(t.add) → \(t.pair).",
                        "If it says “Motion Not Available”: open the photo in \(t.photos) → \(t.photosEdit) → the Live button → move the frame to the middle → \(t.makeKeyPhoto) → \(t.done), then set it again.",
                        "The motion plays when the iPhone wakes. Low Power Mode turns it off.",
                    ])
                    StepCard(number: 2, title: "A clean Home Screen", steps: [
                        "Touch and hold an empty spot until the icons jiggle.",
                        "\(t.edit) → \(t.addPage) for an empty page, then \(t.edit) → \(t.addWidget) → Velvane.",
                        "Dock icons: touch and hold → \(t.removeApp) → \(t.removeHome).",
                        "\(t.edit) → \(t.editPages) → keep only the new page → \(t.done). Your apps stay in the \(t.appLibrary).",
                    ])
                    StepCard(number: 3, title: "Lock Screen widgets", steps: [
                        "Touch and hold the Lock Screen → \(t.customize) → \(t.lockScreen).",
                        "Tap \(t.addWidgets) → Velvane → Label calendar.",
                        "\(t.done).",
                    ])
                }
                .padding(20)
            }
            .background(Color.black)
        }
    }
}

struct StepCard: View {
    var number: Int
    var title: String
    var steps: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(number)").font(Look.title(22)).foregroundStyle(Look.dim)
                Text(title).font(Look.title(24))
            }
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(i + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(.black).frame(width: 20, height: 20).background(Circle().fill(.white.opacity(0.85)))
                    Text(s).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Look.card))
    }
}

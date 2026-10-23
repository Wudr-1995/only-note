// 修复 db.json 里被覆盖掉的 modifiedAt。
//
// 背景：2026-10-23 的测试事故把每条便签的正文清成了 0 字节，
// db.json 里的 modifiedAt 也被一起刷成了事故发生的时间。
// createdAt / color / frame / fontSize / fontFamily / vimEnabled 这些没被碰过，还在。
//
// 这里把 modifiedAt 还原成 createdAt —— 不是猜它原本的值（那个已经没了），
// 而是给一个确定且有意义的排序依据：按创建时间排。
// 用户一旦在便签里打字，App 自己会把 modifiedAt 更新成真实时间。
//
// 用 App 自己的模型 + 编码器，输出的字节跟 App 自己写出来的一致。
//
// 用法：
//   swiftc -O \
//     only-stickies/Models/Note.swift \
//     only-stickies/Models/NoteColor.swift \
//     only-stickies/Models/Frame.swift \
//     only-stickies/Models/Database.swift \
//     docs/design/interaction-review/tools/restore-modified-at.swift \
//     -o /tmp/restore-modified-at
//   /tmp/restore-modified-at <db.json 路径> [--dry-run]
import Foundation

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write(Data("用法: restore-modified-at <db.json> [--dry-run]\n".utf8))
    exit(2)
}
let dbPath = args[1]
let isDryRun = args.contains("--dry-run")

let url = URL(fileURLWithPath: dbPath)
let original = try Data(contentsOf: url)

let decoder = JSONDecoder()
decoder.dateDecodingStrategy = .iso8601
var db = try Note.withLegacyFontSizeFallback(NoteFontSize.defaultValue) {
    try decoder.decode(Database.self, from: original)
}

var changed = 0
for (id, var note) in db.notes {
    guard note.modifiedAt != note.createdAt else { continue }
    note.modifiedAt = note.createdAt
    db.notes[id] = note
    changed += 1
}

// 跟 NoteStore.saveDatabase 用的是同一套编码设置。
let encoder = JSONEncoder()
encoder.dateEncodingStrategy = .iso8601
encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
let encoded = try encoder.encode(db)

if isDryRun {
    // 干跑：验证「原样重新编码」跟磁盘上那份逐字节一致 ——
    // 说明编码设置跟 App 写出来的是同一套。
    let pristine = try Note.withLegacyFontSizeFallback(NoteFontSize.defaultValue) {
        try decoder.decode(Database.self, from: original)
    }
    let roundTrip = try encoder.encode(pristine)
    print("重编码是否与磁盘一致: \(roundTrip == original ? "是" : "否")")
    print("将修改 \(changed) 条便签的 modifiedAt")
    exit(0)
}

if changed == 0 {
    print("没有需要改的 modifiedAt，未写入")
    exit(0)
}

// 原子写：先写临时文件再 rename。
let tmpURL = url.deletingLastPathComponent()
    .appendingPathComponent(".\(url.lastPathComponent).restore-tmp")
try encoded.write(to: tmpURL, options: .atomic)
_ = try FileManager.default.replaceItemAt(url, withItemAt: tmpURL)

print("已还原 \(changed) 条便签的 modifiedAt → \(url.path)")

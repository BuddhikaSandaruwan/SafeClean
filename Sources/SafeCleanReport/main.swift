// Dry run: prints what SafeClean would find and what removing it would mean. Never deletes anything.
//
//   swift run SafeCleanReport                 # top 5 items per category
//   swift run SafeCleanReport --all           # every item
//   swift run SafeCleanReport --skip downloads,trash
//   swift run SafeCleanReport --storage       # what uses the disk (add --private for Documents, Desktop…)

import Foundation
import SafeCleanCore

let args = CommandLine.arguments
let showAll = args.contains("--all")
var skip: Set<String> = []
if let i = args.firstIndex(of: "--skip"), i + 1 < args.count {
    skip = Set(args[i + 1].split(separator: ",").map(String.init))
}

if args.contains("--storage") {
    printStorageBreakdown(includePrivate: args.contains("--private"))
    exit(0)
}

print("SafeClean dry run — nothing will be deleted.\n")
if let disk = DiskInfo.current() {
    print("Disk: \(disk.name) — \(disk.available.byteString) free of \(disk.total.byteString)\n")
}

let resolver = AppOwnerResolver()
let scanner = Scanner()
var grandTotal: Int64 = 0
var suggestedTotal: Int64 = 0

for definition in CategoryCatalog.all() where !skip.contains(definition.id) {
    let result = scanner.scan(definition, resolver: resolver)
    grandTotal += result.totalSize
    let suggested = definition.autoSelect ? result.items.filter(\.suggested) : []
    suggestedTotal += suggested.reduce(0) { $0 + $1.size }

    print("■ \(definition.name)  [\(definition.risk.title)]  \(result.totalSize.byteString) in \(result.items.count) items")
    print("  If removed: \(definition.impact)")
    if definition.requiresAdmin { print("  🔒 Needs your administrator password to clean.") }
    if !result.runningRelatedApps.isEmpty {
        print("  ⚠︎ Open now: \(result.runningRelatedApps.joined(separator: ", ")) — quit before cleaning.")
    }
    for url in result.accessDenied {
        print("  ⚠︎ macOS blocked access to \(url.tildePath) (needs Full Disk Access).")
    }
    if !result.anyRootExists { print("  (not on this Mac)") }

    for item in (showAll ? result.items : Array(result.items.prefix(5))) {
        let mark = item.suggested && definition.autoSelect ? "[x]" : "[ ]"
        let size = item.size.byteString.padding(toLength: 10, withPad: " ", startingAt: 0)
        print("   \(mark) \(size) \(item.name)\(item.detail.map { " — \($0)" } ?? "")")
        if let note = item.note { print("         \(item.noteIsWarning ? "⚠︎" : "→") \(note)") }
        if !item.contents.isEmpty {
            let inside = item.contents.prefix(4).map { "\($0.kind.shortTitle) \($0.size.byteString)" }
            print("         Inside: \(inside.joined(separator: " · "))")
        }
    }
    if !showAll && result.items.count > 5 { print("   … and \(result.items.count - 5) more (use --all)") }
    print("")
}

print("Total found: \(grandTotal.byteString). Pre-selected as low risk: \(suggestedTotal.byteString).")


func printStorageBreakdown(includePrivate: Bool) {
    print("SafeClean storage breakdown — read only.\n")
    let analyzer = StorageAnalyzer()
    let resolver = AppOwnerResolver()
    let areas = StorageCatalog.areas().filter { includePrivate || !$0.isPrivate }
    let start = Date()
    var results: [StorageAreaResult] = []
    for area in areas {
        let t = Date()
        let result = analyzer.analyze(area, resolver: resolver)
        results.append(result)
        FileHandle.standardError.write("  measured \(area.name) in \(String(format: "%.1f", Date().timeIntervalSince(t)))s\n".data(using: .utf8)!)
    }
    FileHandle.standardError.write("  total \(String(format: "%.1f", Date().timeIntervalSince(start)))s\n\n".data(using: .utf8)!)

    let measured = results.reduce(Int64(0)) { $0 + $1.size }
    for result in results.sorted(by: { $0.size > $1.size }) where result.found {
        print("■ \(result.size.byteString.padding(toLength: 10, withPad: " ", startingAt: 0)) \(result.area.name)")
        for url in result.denied { print("     ⚠︎ no access: \(url.tildePath)") }
        if result.partial { print("     (some folders inside couldn't be read)") }
        for entry in result.entries.prefix(6) where entry.size > 0 {
            var line = "     \(entry.size.byteString.padding(toLength: 10, withPad: " ", startingAt: 0)) \(entry.name)"
            if let owner = entry.ownerName { line += " [\(owner)]" }
            if let inside = entry.biggestInside, entry.biggestInsideSize > 0 {
                line += " — biggest inside: \(inside) \(entry.biggestInsideSize.byteString)"
            }
            if let opened = entry.lastOpened { line += " — last opened \(opened.formatted(date: .abbreviated, time: .omitted))" }
            print(line)
            if let note = entry.note { print("                → \(note)") }
        }
    }
    if let disk = DiskInfo.current() {
        print("\nUsed \(disk.used.byteString) of \(disk.total.byteString). Measured above: \(measured.byteString). Everything else: \(max(disk.used - measured, 0).byteString).")
    }
}

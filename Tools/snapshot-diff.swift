// Restructure phase 0 [R1-M1] (PigTV docs/specs/restructure-plan.md): compares two snapshot sets (Tools/snapshots.sh).
//   snapshot-diff <baseline> <candidate> [--noise <baseline-2>] [--channel 8] [--max-fraction 0.0005] [--dilate 6] [--max-masked 0.15]
//                [--out <dir>] [--screens a,b]
// --screens: only these screens were taken; the baseline's others are counted, not missed. One of these that is not there still is.
// Each <device>-<screen>-<appearance>.png in <baseline> must be in <candidate> at the same size, and differ in no more than
// --max-fraction of its pixels (a pixel differs when a channel moves more than --channel of 255). Pixels that differ between
// two captures of the same build (--noise: clocks, live times, a caret) are left out, widened by --dilate points so text
// that ticks does not count. So are those that keep changing over a picture's own <folder>/moving/<name>-moving-<n>.png,
// in either of the two: a screen that never settled has a few, since a pair can show a spinner at the same moment of its turn. A shot whose two baselines differ over more than --max-masked of it is not masked (the mask would
// hide the screen, and pass anything): it must match either baseline, else it is REVIEW, to be looked at. A "-unsettled" suffix (the screen never stopped changing) is ignored for the match and noted.
// Writes <out>/<name>-diff.png (changes red over a dimmed candidate) for each failure. A baseline folder with no candidate folder is one line.
// --results <file>: one line per picture, its verdict (ok, differs, new, gone) and name; with it, a picture only one side has is a difference.
// It also judges locally there: more than --tile-pixels (20) changed pixels in any 32 x 32 tile is a difference, however small a part of the
// picture that is (a changed word is under --max-fraction), and a picture whose two baselines are too different to mask always is one.
// So is one whose two baselines differ (by that measure) where neither keeps moving: something came in time for one of them only.
// So is one that settles where both baselines never did, or the other way round, and one that moves where they don't.
// --pair: the two are captures of one build; only says what moves by itself in each, and how much of the picture that masks. Exit 0, or 2.
// Exit 0: all match; 1: any differs; 2: not compared (nothing to compare, or a picture that can't be read).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Image {
    let width: Int, height: Int
    var pixels: [UInt8] // RGBA8
}

func load(_ url: URL) -> Image? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    let w = cg.width, h = cg.height
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let ok = pixels.withUnsafeMutableBytes { buffer -> Bool in
        guard let context = CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return true
    }
    return ok ? Image(width: w, height: h, pixels: pixels) : nil
}

func save(_ image: Image, to url: URL) {
    var pixels = image.pixels
    pixels.withUnsafeMutableBytes { buffer in
        guard let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let cg = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, cg, nil)
        CGImageDestinationFinalize(destination)
    }
}

/// true where any channel of a and b differs by more than `threshold`.
func differing(_ a: Image, _ b: Image, threshold: Int) -> [Bool] {
    var out = [Bool](repeating: false, count: a.width * a.height)
    a.pixels.withUnsafeBufferPointer { pa in
        b.pixels.withUnsafeBufferPointer { pb in
            for i in 0..<(a.width * a.height) {
                let o = i * 4
                if abs(Int(pa[o]) - Int(pb[o])) > threshold || abs(Int(pa[o + 1]) - Int(pb[o + 1])) > threshold
                    || abs(Int(pa[o + 2]) - Int(pb[o + 2])) > threshold { out[i] = true }
            }
        }
    }
    return out
}

/// The mask widened by `radius` pixels (a box), in two running-count passes.
func dilate(_ mask: [Bool], width: Int, height: Int, radius: Int) -> [Bool] {
    guard radius > 0 else { return mask }
    var horizontal = [Bool](repeating: false, count: mask.count)
    for y in 0..<height {
        var count = 0
        let row = y * width
        for x in 0..<min(radius, width) where mask[row + x] { count += 1 }
        for x in 0..<width {
            if x + radius < width, mask[row + x + radius] { count += 1 }
            if x - radius - 1 >= 0, mask[row + x - radius - 1] { count -= 1 }
            horizontal[row + x] = count > 0
        }
    }
    var out = [Bool](repeating: false, count: mask.count)
    for x in 0..<width {
        var count = 0
        for y in 0..<min(radius, height) where horizontal[y * width + x] { count += 1 }
        for y in 0..<height {
            if y + radius < height, horizontal[(y + radius) * width + x] { count += 1 }
            if y - radius - 1 >= 0, horizontal[(y - radius - 1) * width + x] { count -= 1 }
            out[y * width + x] = count > 0
        }
    }
    return out
}

func shots(in folder: String) -> [String: URL] {
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
    var out: [String: URL] = [:]
    for name in names where name.hasSuffix(".png") && !name.hasSuffix("-diff.png") {
        let key = String(name.dropLast(4)).replacingOccurrences(of: "-unsettled", with: "")
        out[key] = URL(fileURLWithPath: folder).appendingPathComponent(name)
    }
    return out
}

/// The other pictures of the ones that never settled, by picture.
func moving(in folder: String) -> [String: [URL]] {
    let beside = URL(fileURLWithPath: folder).appendingPathComponent("moving")
    var out: [String: [URL]] = [:]
    for name in ((try? FileManager.default.contentsOfDirectory(atPath: beside.path)) ?? []).sorted() where name.hasSuffix(".png") {
        guard let mark = name.range(of: "-moving-", options: .backwards) else { continue }
        out[String(name[..<mark.lowerBound]), default: []].append(beside.appendingPathComponent(name))
    }
    return out
}

/// Where a picture that never settled moves: what changed at least twice over the shots before it (`earlier`, in order) and itself.
/// Something that arrives late changes once, and stays part of the comparison. nil when a shot can't be read or is another size.
func turns(_ shot: Image, _ earlier: [URL]) -> [Bool]? {
    var once = [Bool](repeating: false, count: shot.width * shot.height), twice = once
    var last: Image?
    for n in 0...earlier.count where !earlier.isEmpty {
        guard let next = n < earlier.count ? load(earlier[n]) : shot, next.width == shot.width, next.height == shot.height else { return nil }
        if let last {
            for (i, differs) in differing(last, next, threshold: channel).enumerated() where differs {
                if once[i] { twice[i] = true } else { once[i] = true }
            }
        }
        last = next
    }
    return twice
}

/// What moves by itself in one build, from its two captures: `mask` where either of them turns, widened, and `apart` where they differ
/// anywhere else. Something that had come in time for one of them only is not movement: it must not be masked. nil: a shot can't be read.
func movement(_ key: String, _ a: Image, _ b: Image, _ first: [String: [URL]], _ second: [String: [URL]]) -> (mask: [Bool], apart: [Bool])? {
    guard var mask = turns(a, first[key] ?? []), let two = turns(b, second[key] ?? []) else { return nil }
    for i in 0..<mask.count where two[i] { mask[i] = true }
    mask = dilate(mask, width: a.width, height: a.height, radius: dilation)
    var apart = differing(a, b, threshold: channel)
    for i in 0..<apart.count where mask[i] { apart[i] = false }
    return (mask, apart)
}

var args = Array(CommandLine.arguments.dropFirst())
func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let value = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return value
}
let noiseDir = option("--noise")
let channel = Int(option("--channel") ?? "8") ?? 8
let maxFraction = Double(option("--max-fraction") ?? "0.0005") ?? 0.0005
let dilation = Int(option("--dilate") ?? "6") ?? 6
let maxMasked = Double(option("--max-masked") ?? "0.15") ?? 0.15
let outDir = option("--out")
let resultsPath = option("--results")
let tilePixels = Int(option("--tile-pixels") ?? "20") ?? 20
let isPair = args.contains("--pair")
args.removeAll { $0 == "--pair" }
let taken = option("--screens").map { Set($0.split(separator: ",").map(String.init)) }

/// <device>-<screen>-[landscape-]<appearance> -> <screen>.
func screen(of key: String) -> String {
    var parts = key.split(separator: "-").map(String.init).dropFirst()
    if parts.last == "light" || parts.last == "dark" { parts.removeLast() }
    if parts.last == "landscape" { parts.removeLast() }
    return parts.joined(separator: "-")
}
guard args.count == 2 else {
    FileHandle.standardError.write(Data("usage: snapshot-diff <baseline> <candidate> [--noise <dir>] [--channel n] [--max-fraction f] [--dilate px] [--out dir]\n".utf8))
    exit(2)
}
let everything = shots(in: args[0])
let baseline = everything.filter { taken?.contains(screen(of: $0.key)) ?? true }
let candidate = shots(in: args[1]), noise = noiseDir.map(shots(in:)) ?? [:]
let stillTurning = moving(in: args[0]), noiseTurning = noiseDir.map(moving(in:)) ?? [:], candidateTurning = moving(in: args[1])
func neverSettled(_ picture: URL) -> Bool { picture.lastPathComponent.contains("-unsettled") }
guard !baseline.isEmpty else { print("snapshot-diff: no baseline shots in \(args[0])"); exit(2) }
guard !candidate.isEmpty else { print("snapshot-diff: no shots in \(args[1]): this device was not captured"); exit(resultsPath == nil ? 1 : 2) }
if let outDir { try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true) }

/// The most changed pixels in one 32 x 32 tile.
func worstTile(_ changed: [Bool], ignoring ignore: [Bool], width: Int) -> Int {
    let columns = (width + 31) / 32
    var tiles = [Int](repeating: 0, count: columns * ((changed.count / width + 31) / 32))
    for i in 0..<changed.count where changed[i] && !ignore[i] { tiles[i / width / 32 * columns + i % width / 32] += 1 }
    return tiles.max() ?? 0
}

if isPair {
    var broken = 0, still = 0
    for key in baseline.keys.sorted() {
        guard let a = load(baseline[key]!), let b = candidate[key].flatMap(load), a.width == b.width, a.height == b.height else {
            print("UNREADABLE \(key): not a pair"); broken += 1; continue
        }
        guard let moved = movement(key, a, b, stillTurning, candidateTurning) else {
            print("UNREADABLE \(key): its moving pictures"); broken += 1; continue
        }
        let masked = Double(moved.mask.filter { $0 }.count) / Double(moved.mask.count), apart = moved.apart.filter { $0 }.count
        if masked == 0, apart == 0 { still += 1; continue }
        let tile = worstTile(moved.apart, ignoring: moved.mask, width: a.width), bad = masked > maxMasked || tile > tilePixels
        print("\(bad ? "UNSTABLE" : "moves   ") \(key): " + String(format: "%.2f%% masked", masked * 100)
            + ", the two differ in \(apart) px elsewhere, at most \(tile) in a tile" + (bad ? ": every check will ask to look at it" : ""))
    }
    print("snapshot-diff: \(baseline.count) pairs, \(still) the same to the pixel")
    exit(broken == 0 ? 0 : 2)
}

var failures = 0, unsettled = 0, unreadable = 0
var results: [String] = []
for key in baseline.keys.sorted() {
    let base = baseline[key]!
    guard let cand = candidate[key] else { print("MISSING  \(key): not in the candidate"); failures += 1; results.append("gone\t\(key)"); continue }
    if base.lastPathComponent.contains("-unsettled") || cand.lastPathComponent.contains("-unsettled") { unsettled += 1 }
    guard let a = load(base), let b = load(cand) else { print("UNREADABLE \(key)"); failures += 1; unreadable += 1; continue }
    guard a.width == b.width, a.height == b.height else {
        print("SIZE     \(key): \(a.width)x\(a.height) -> \(b.width)x\(b.height)"); failures += 1; results.append("differs\t\(key)"); continue
    }
    var ignore = [Bool](repeating: false, count: a.width * a.height)
    var changed = differing(a, b, threshold: channel)
    var masked = 0.0, unstable = false, settling = ""
    if resultsPath != nil {
        // The candidate's own movement counts where the mask does not cover it.
        guard let its = turns(b, candidateTurning[key] ?? []) else { print("UNREADABLE \(key): its moving pictures"); failures += 1; unreadable += 1; continue }
        for i in 0..<changed.count where its[i] { changed[i] = true }
        let before = [base, noise[key]].compactMap { $0 }.map(neverSettled)
        if neverSettled(cand), !before.contains(true) { settling = ", it never settles now" }
        if !neverSettled(cand), !before.contains(false) { settling = ", it settles now" }
    }
    if noiseDir != nil, resultsPath != nil, noise[key].flatMap(load) == nil {
        print("UNREADABLE \(key): its second capture"); failures += 1; unreadable += 1; continue
    }
    if let n = noise[key].flatMap(load) {
        if n.width == a.width, n.height == a.height {
            guard let moved = movement(key, a, n, stillTurning, noiseTurning) else {
                print("UNREADABLE \(key): its moving pictures"); failures += 1; unreadable += 1; continue
            }
            ignore = moved.mask
            if resultsPath == nil { // captures on the real clock: all that differs is taken for time
                for (i, differs) in dilate(moved.apart, width: a.width, height: a.height, radius: dilation).enumerated() where differs { ignore[i] = true }
            } else {
                unstable = worstTile(moved.apart, ignoring: ignore, width: a.width) > tilePixels
            }
            masked = Double(ignore.filter { $0 }.count) / Double(ignore.count)
        }
        if unstable || masked > maxMasked || n.width != a.width || n.height != a.height {
            unstable = true
            ignore = [Bool](repeating: false, count: ignore.count)
            if n.width == b.width, n.height == b.height {
                let other = differing(n, b, threshold: channel)
                if other.filter({ $0 }).count < changed.filter({ $0 }).count { changed = other }
            }
        }
    }
    var count = 0
    for i in 0..<changed.count where changed[i] && !ignore[i] { count += 1 }
    let fraction = Double(count) / Double(changed.count)
    let tile = worstTile(changed, ignoring: ignore, width: a.width)
    let matches = fraction <= maxFraction && (resultsPath == nil || (tile <= tilePixels && !unstable && settling.isEmpty))
    let verdict = matches ? "ok      " : unstable ? "REVIEW  " : "DIFFERS "
    let line = "\(verdict) \(key): " + String(format: "%.4f%% changed (%d px, at most %d in a tile), ", fraction * 100, count, tile)
        + (unstable ? "against the nearer of two baselines that differ from each other" : String(format: "%.2f%% masked as noise", masked * 100))
    print(line + settling)
    results.append("\(matches ? "ok" : "differs")\t\(key)")
    if !matches {
        failures += 1
        if let outDir {
            var diff = b
            for i in 0..<changed.count {
                let o = i * 4
                if changed[i] && !ignore[i] { diff.pixels[o] = 255; diff.pixels[o + 1] = 0; diff.pixels[o + 2] = 0 }
                else { for c in 0..<3 { diff.pixels[o + c] = diff.pixels[o + c] / 3 } }
            }
            save(diff, to: URL(fileURLWithPath: outDir).appendingPathComponent("\(key)-diff.png"))
        }
    }
}
for key in candidate.keys.sorted() where everything[key] == nil {
    print("NEW      \(key): not in the baseline (not compared)")
    results.append("new\t\(key)")
    if resultsPath != nil { failures += 1 }
}
print("snapshot-diff: \(baseline.count) compared, \(failures) differ, \(everything.count - baseline.count) not taken, \(unsettled) never settled (noise mask: \(noiseDir ?? "none"))")
if let resultsPath {
    do { try results.map { $0 + "\n" }.joined().write(toFile: resultsPath, atomically: true, encoding: .utf8) }
    catch { print("snapshot-diff: could not write \(resultsPath)"); exit(2) }
}
exit(unreadable > 0 ? 2 : failures == 0 ? 0 : 1)

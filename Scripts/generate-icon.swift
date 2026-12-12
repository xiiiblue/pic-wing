import Foundation

@main
enum IconGenerator {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else {
            fputs("请指定输出的iconset目录。\n", stderr)
            exit(1)
        }
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let suffix = scale == 2 ? "@2x" : ""
                let path = directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
                let data = try PicWingArtwork.png(pixels: size * scale, appIcon: true)
                try data.write(to: path, options: .atomic)
            }
        }
    }
}

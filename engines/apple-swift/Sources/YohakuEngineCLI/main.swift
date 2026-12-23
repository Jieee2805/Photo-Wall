import Foundation
import YohakuEngine

@main
struct YohakuEngineMain {
    static func main() async {
        let args = CommandLine.arguments
        guard args.count >= 2 else {
            fputs("Usage: yohaku-engine <scan|thumb|thumb-hdr|batch-thumb-hdr|extract-mp4|render-scene|render-live|package-motion|package-apple-live|import-live-photo|stitch-gainmap|render-prop> [args...]\n", stderr)
            exit(1)
        }

        let cmd = args[1]
        do {
            switch cmd {
            case "scan":
                let inputData = FileHandle.standardInput.readDataToEndOfFile()
                let outData = try YohakuEngineAPI.scanBatchJSON(inputData)
                FileHandle.standardOutput.write(outData)

            case "thumb":
                guard args.count >= 5 else {
                    fputs("Usage: yohaku-engine thumb <srcPath> <dstPath> <maxEdge>\n", stderr)
                    exit(1)
                }
                try YohakuEngineAPI.generateThumbnail(
                    srcPath: args[2],
                    dstPath: args[3],
                    maxEdge: Int(args[4]) ?? 1280
                )

            case "thumb-hdr":
                guard args.count >= 5 else {
                    fputs("Usage: yohaku-engine thumb-hdr <srcPath> <dstPath> <maxEdge> [gain] [proofJson]\n", stderr)
                    exit(1)
                }
                let proofData = args.count > 6 ? Data(args[6].utf8) : nil
                try YohakuEngineAPI.generateHDRThumbnail(
                    srcPath: args[2],
                    dstPath: args[3],
                    maxEdge: Int(args[4]) ?? 1280,
                    gain: args.count > 5 ? (Double(args[5]) ?? 1) : 1,
                    proofJSON: proofData
                )

            case "batch-thumb-hdr":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine batch-thumb-hdr <reqJsonOrPath>\n", stderr)
                    exit(1)
                }
                let data = try args[2].hasPrefix("{")
                    ? Data(args[2].utf8)
                    : Data(contentsOf: URL(fileURLWithPath: args[2]))
                let result = try YohakuEngineAPI.batchGenerateHDRThumbnailsJSON(data)
                fputs("batch-thumb-hdr generated \(result.generated)/\(result.total)\n", stderr)

            case "extract-mp4":
                guard args.count >= 6 else {
                    fputs("Usage: yohaku-engine extract-mp4 <srcPath> <offset> <length> <dstPath>\n", stderr)
                    exit(1)
                }
                try YohakuEngineAPI.extractMP4(
                    from: args[2],
                    offset: Int64(args[3]) ?? 0,
                    length: Int64(args[4]) ?? 0,
                    to: args[5]
                )

            case "render-scene":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine render-scene <manifestPath>\n", stderr)
                    exit(1)
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
                try YohakuEngineAPI.renderSceneJSON(data)

            case "render-live":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine render-live <manifestPath>\n", stderr)
                    exit(1)
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
                try await YohakuEngineAPI.renderLiveJSON(data)

            case "package-motion":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine package-motion <reqJsonPath>\n", stderr)
                    exit(1)
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
                try YohakuEngineAPI.packageMotionJSON(data)

            case "package-apple-live":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine package-apple-live <reqJsonPath>\n", stderr)
                    exit(1)
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
                try await YohakuEngineAPI.packageAppleLiveJSON(data)

            case "import-live-photo":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine import-live-photo <livpPath>\n", stderr)
                    exit(1)
                }
                try await YohakuEngineAPI.importLivePhotoToPhotos(livpPath: args[2])

            case "stitch-gainmap":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine stitch-gainmap <reqJsonPath>\n", stderr)
                    exit(1)
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
                try YohakuEngineAPI.stitchGainMapJSON(data)

            case "render-prop":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine render-prop <reqJsonOrPath>\n", stderr)
                    exit(1)
                }
                let data = try args[2].hasPrefix("{")
                    ? Data(args[2].utf8)
                    : Data(contentsOf: URL(fileURLWithPath: args[2]))
                try YohakuEngineAPI.renderPropJSON(data)

            default:
                fputs("Unknown command: \(cmd)\n", stderr)
                exit(1)
            }
        } catch {
            fputs("ERROR: \(error.localizedDescription)\n", stderr)
            exit(2)
        }
    }
}

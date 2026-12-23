import Foundation

@main
struct YohakuEngineMain {
    static func main() async {
        let args = CommandLine.arguments
        guard args.count >= 2 else {
            fputs("Usage: yohaku-engine <scan|thumb|extract-mp4|render-scene|render-live|package-motion|package-apple-live|stitch-gainmap> [args...]\n", stderr)
            exit(1)
        }

        let cmd = args[1]
        do {
            switch cmd {
            case "scan":
                let inputData = FileHandle.standardInput.readDataToEndOfFile()
                let req = try JSONDecoder().decode(ScanRequest.self, from: inputData)
                let results = HDRCompositor.scanBatch(request: req)
                let enc = JSONEncoder()
                let outData = try enc.encode(results)
                FileHandle.standardOutput.write(outData)

            case "thumb":
                guard args.count >= 5 else {
                    fputs("Usage: yohaku-engine thumb <srcPath> <dstPath> <maxEdge>\n", stderr)
                    exit(1)
                }
                let src = args[2]
                let dst = args[3]
                let maxEdge = Int(args[4]) ?? 1280
                try HDRCompositor.generateThumbnail(srcPath: src, dstPath: dst, maxEdge: maxEdge)

            case "thumb-hdr":
                guard args.count >= 5 else {
                    fputs("Usage: yohaku-engine thumb-hdr <srcPath> <dstPath> <maxEdge>\n", stderr)
                    exit(1)
                }
                let proof = args.count > 6 ? try? JSONDecoder().decode(RenderToneConfig.self, from:Data(args[6].utf8)) : nil
                try HDRCompositor.generateHDRThumbnail(
                    srcPath: args[2],
                    dstPath: args[3],
                    maxEdge: Int(args[4]) ?? 1280, gain: args.count > 5 ? (Double(args[5]) ?? 1) : 1, proof: proof
                )

            case "batch-thumb-hdr":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine batch-thumb-hdr <reqJsonPath>\n", stderr)
                    exit(1)
                }
                let data = try args[2].hasPrefix("{") ? Data(args[2].utf8) : Data(contentsOf: URL(fileURLWithPath: args[2]))
                let req = try JSONDecoder().decode(BatchThumbHDRRequest.self, from: data)
                let count = HDRCompositor.batchGenerateHDRThumbnails(request: req)
                fputs("batch-thumb-hdr generated \(count)/\(req.items.count)\n", stderr)

            case "extract-mp4":
                guard args.count >= 6 else {
                    fputs("Usage: yohaku-engine extract-mp4 <srcPath> <offset> <length> <dstPath>\n", stderr)
                    exit(1)
                }
                try MotionPhotoParser.extractMP4(
                    from: args[2],
                    offset: Int64(args[3]) ?? 0,
                    length: Int64(args[4]) ?? 0,
                    to: URL(fileURLWithPath: args[5])
                )

            case "render-scene":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine render-scene <manifestPath>\n", stderr)
                    exit(1)
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
                let manifest = try JSONDecoder().decode(RenderSceneManifest.self, from: data)
                try HDRCompositor.renderScene(manifest: manifest)

            case "render-live":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine render-live <manifestPath>\n", stderr)
                    exit(1)
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
                let manifest = try JSONDecoder().decode(RenderLiveManifest.self, from: data)
                try await LiveVideoRenderer.render(manifest: manifest)

            case "package-motion":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine package-motion <reqJsonPath>\n", stderr)
                    exit(1)
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
                let req = try JSONDecoder().decode(PackageMotionRequest.self, from: data)
                try MotionPhotoParser.packageMotionPhoto(request: req)

            case "package-apple-live":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine package-apple-live <reqJsonPath>\n", stderr)
                    exit(1)
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
                let req = try JSONDecoder().decode(PackageAppleLiveRequest.self, from: data)
                try await MotionPhotoParser.packageAppleLivePhoto(request: req)

            case "import-live-photo":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine import-live-photo <livpPath>\n", stderr)
                    exit(1)
                }
                try await MotionPhotoParser.importLivePhotoToPhotos(livpPath: args[2])

            case "stitch-gainmap":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine stitch-gainmap <reqJsonPath>\n", stderr)
                    exit(1)
                }
                let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
                let req = try JSONDecoder().decode(StitchGainMapRequest.self, from: data)
                try HDRCompositor.stitchGainMap(request: req)

            case "render-prop":
                guard args.count >= 3 else {
                    fputs("Usage: yohaku-engine render-prop <reqJsonOrPath>\n", stderr)
                    exit(1)
                }
                let data = try args[2].hasPrefix("{")
                    ? Data(args[2].utf8)
                    : Data(contentsOf: URL(fileURLWithPath: args[2]))
                let req = try JSONDecoder().decode(RenderPropRequest.self, from: data)
                try PBRStudioRenderer.renderPropToFile(request: req)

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

import Foundation
import zlib

/// Reads gzipped vector/terrain tile slices directly from `cities.bin` and `terrain.bin`
/// using byte ranges in `cityIndex.json` and `terrainIndex.json`.
public final class AtlasBinaryStore: Sendable {
    private let citiesBinURL: URL
    private let terrainBinURL: URL
    private let cityIndex: [String: [Int]]
    private let terrainIndex: [String: [Int]]

    public init?(
        citiesBinURL: URL,
        terrainBinURL: URL,
        cityIndexURL: URL,
        terrainIndexURL: URL
    ) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: citiesBinURL.path),
              fm.fileExists(atPath: terrainBinURL.path),
              let cData = try? Data(contentsOf: cityIndexURL),
              let tData = try? Data(contentsOf: terrainIndexURL),
              let cIdx = try? JSONDecoder().decode([String: [Int]].self, from: cData),
              let tIdx = try? JSONDecoder().decode([String: [Int]].self, from: tData) else {
            return nil
        }
        self.citiesBinURL = citiesBinURL
        self.terrainBinURL = terrainBinURL
        self.cityIndex = cIdx
        self.terrainIndex = tIdx
    }

    /// Convenience initializer searching a resource bundle first, then fallback filesystem directory.
    public static func discover(bundle: Bundle = .main, fallbackDirs: [URL] = []) -> AtlasBinaryStore? {
        if let cb = bundle.url(forResource: "cities", withExtension: "bin"),
           let tb = bundle.url(forResource: "terrain", withExtension: "bin"),
           let ci = bundle.url(forResource: "cityIndex", withExtension: "json"),
           let ti = bundle.url(forResource: "terrainIndex", withExtension: "json"),
           let store = AtlasBinaryStore(citiesBinURL: cb, terrainBinURL: tb, cityIndexURL: ci, terrainIndexURL: ti) {
            return store
        }
        for root in fallbackDirs {
            let candidates: [(URL, URL, URL, URL)] = [
                (
                    root.appendingPathComponent("server/cities.bin"),
                    root.appendingPathComponent("server/terrain.bin"),
                    root.appendingPathComponent("shared/cityIndex.json"),
                    root.appendingPathComponent("shared/terrainIndex.json")
                ),
                (
                    root.appendingPathComponent("cities.bin"),
                    root.appendingPathComponent("terrain.bin"),
                    root.appendingPathComponent("cityIndex.json"),
                    root.appendingPathComponent("terrainIndex.json")
                ),
            ]
            for (cb, tb, ci, ti) in candidates {
                if let store = AtlasBinaryStore(citiesBinURL: cb, terrainBinURL: tb, cityIndexURL: ci, terrainIndexURL: ti) {
                    return store
                }
            }
        }
        return nil
    }

    public func readDecompressedTileJSON(for rawKey: String) -> String? {
        let isDem = rawKey.hasPrefix("dem-")
        let key = isDem ? String(rawKey.dropFirst(4)) : rawKey
        let index = isDem ? terrainIndex : cityIndex
        guard let range = index[key], range.count >= 2 else { return nil }
        let offset = UInt64(range[0])
        let length = range[1]
        guard length > 0 else { return nil }

        let fileURL = isDem ? terrainBinURL : citiesBinURL
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }

        do {
            try handle.seek(toOffset: offset)
            guard let compressed = try handle.read(upToCount: length), compressed.count == length else {
                return nil
            }
            guard let inflated = Self.gunzip(compressed) else { return nil }
            return String(data: inflated, encoding: .utf8)
        } catch {
            return nil
        }
    }

    /// Standard RFC 1952 gzip decompression via zlib (`15 + 32` windowBits enables gzip header detection).
    public static func gunzip(_ data: Data) -> Data? {
        guard !data.isEmpty else { return nil }
        var stream = z_stream()
        stream.zalloc = nil
        stream.zfree = nil
        stream.opaque = nil

        let initStatus = inflateInit2_(&stream, 15 + 32, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard initStatus == Z_OK else { return nil }
        defer { inflateEnd(&stream) }

        var output = Data(capacity: data.count * 4)
        let chunkSize = 65_536
        var chunk = [UInt8](repeating: 0, count: chunkSize)

        let success = data.withUnsafeBytes { rawBuffer -> Bool in
            guard let base = rawBuffer.bindMemory(to: Bytef.self).baseAddress else { return false }
            stream.next_in = UnsafeMutablePointer<Bytef>(mutating: base)
            stream.avail_in = uInt(data.count)

            var status: Int32 = Z_OK
            repeat {
                status = chunk.withUnsafeMutableBufferPointer { dstBuf -> Int32 in
                    stream.next_out = dstBuf.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(chunk, count: produced)
                }
            } while status == Z_OK

            return status == Z_STREAM_END
        }

        return success ? output : nil
    }
}

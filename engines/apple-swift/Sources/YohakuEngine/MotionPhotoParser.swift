import Foundation
import AVFoundation
import ImageIO
import CoreMedia
import Photos
import UniformTypeIdentifiers

struct MotionPhotoInfo {
    let isLive: Bool
    let mp4Offset: Int64?
    let mp4Length: Int64?
    let presentationTimestampUs: Int64?
}

enum MotionPhotoParser {

    // MARK: - Detect Motion Photo (Xiaomi 17 Ultra / 15 Ultra / Google / Pixel)

    static func inspect(url: URL) -> MotionPhotoInfo {
        guard let fh = try? FileHandle(forReadingFrom: url) else {
            return MotionPhotoInfo(isLive: false, mp4Offset: nil, mp4Length: nil, presentationTimestampUs: nil)
        }
        defer { try? fh.close() }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        guard fileSize > 1024 else {
            return MotionPhotoInfo(isLive: false, mp4Offset: nil, mp4Length: nil, presentationTimestampUs: nil)
        }

        // Read first 512KB to find Primary XMP packet (fast — never loads 25MB into RAM!)
        let headLen = min(Int(fileSize), 524_288)
        guard let head = try? fh.read(upToCount: headLen), head.count >= 4 else {
            return MotionPhotoInfo(isLive: false, mp4Offset: nil, mp4Length: nil, presentationTimestampUs: nil)
        }

        // Check JPEG SOI
        guard head[0] == 0xFF && head[1] == 0xD8 else {
            return MotionPhotoInfo(isLive: false, mp4Offset: nil, mp4Length: nil, presentationTimestampUs: nil)
        }

        // Parse primary XMP
        var mp4LengthFromXmp: Int64?
        var presentationTs: Int64?
        var isMotionTagged = false

        if let xmpString = extractFirstXMP(from: head) {
            if xmpString.contains("MotionPhoto=\"1\"") || xmpString.contains("MotionPhoto>1<") || xmpString.contains("MicroVideo=\"1\"") {
                isMotionTagged = true
            }
            if let tsMatch = firstRegexCapture(in: xmpString, pattern: #"MotionPhotoPresentationTimestampUs=\"(\d+)\""#),
               let ts = Int64(tsMatch) {
                presentationTs = ts
            } else if let tsMatch = firstRegexCapture(in: xmpString, pattern: #"MicroVideoPresentationTimestampUs=\"(\d+)\""#),
                      let ts = Int64(tsMatch) {
                presentationTs = ts
            }

            // Google/Xiaomi Container:Directory MotionPhoto item length
            if let lenStr = firstRegexCapture(
                in: xmpString,
                pattern: #"Item:Mime=\"video/mp4\"[^>]*Item:Length=\"(\d+)\""#
            ) ?? firstRegexCapture(
                in: xmpString,
                pattern: #"Item:Length=\"(\d+)\"[^>]*Item:Mime=\"video/mp4\""#
            ) ?? firstRegexCapture(
                in: xmpString,
                pattern: #"Item:Semantic=\"MotionPhoto\"[^>]*Item:Length=\"(\d+)\""#
            ) ?? firstRegexCapture(
                in: xmpString,
                pattern: #"Item:Length=\"(\d+)\"[^>]*Item:Semantic=\"MotionPhoto\""#
            ),
               let len = Int64(lenStr), len > 1024, len < fileSize {
                mp4LengthFromXmp = len
            }

            // Legacy MicroVideoOffset fallback
            if mp4LengthFromXmp == nil,
               let offStr = firstRegexCapture(in: xmpString, pattern: #"MicroVideoOffset=\"(\d+)\""#),
               let off = Int64(offStr), off > 1024, off < fileSize {
                mp4LengthFromXmp = off
            }
        }

        if let mp4Len = mp4LengthFromXmp {
            let candidateOffset = fileSize - mp4Len
            if validateMp4Box(fileHandle: fh, offset: candidateOffset, fileSize: fileSize) {
                return MotionPhotoInfo(
                    isLive: true,
                    mp4Offset: candidateOffset,
                    mp4Length: mp4Len,
                    presentationTimestampUs: presentationTs ?? 0
                )
            }
        }

        // Fallback scan for MotionPhoto-tagged files without Container Length (search tail 12MB)
        if isMotionTagged {
            let scanLen = min(fileSize, 16 * 1024 * 1024)
            let scanStart = fileSize - scanLen
            try? fh.seek(toOffset: UInt64(scanStart))
            if let tailData = try? fh.read(upToCount: Int(scanLen)) {
                let ftypBytes = Data("ftyp".utf8)
                var searchRange = tailData.startIndex..<tailData.endIndex
                while let range = tailData.range(of: ftypBytes, options: .backwards, in: searchRange) {
                    let boxStartRel = range.lowerBound - 4
                    if boxStartRel >= 0 {
                        let absOffset = scanStart + Int64(boxStartRel)
                        if validateMp4Box(fileHandle: fh, offset: absOffset, fileSize: fileSize) {
                            return MotionPhotoInfo(
                                isLive: true,
                                mp4Offset: absOffset,
                                mp4Length: fileSize - absOffset,
                                presentationTimestampUs: presentationTs ?? 0
                            )
                        }
                    }
                    if boxStartRel <= tailData.startIndex { break }
                    searchRange = tailData.startIndex..<boxStartRel
                }
            }
        }

        return MotionPhotoInfo(isLive: false, mp4Offset: nil, mp4Length: nil, presentationTimestampUs: nil)
    }

    static func extractMP4(from photoPath: String, offset: Int64, length: Int64, to outputURL: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: outputURL.path) {
            return
        }
        try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fh = try FileHandle(forReadingFrom: URL(fileURLWithPath: photoPath))
        defer { try? fh.close() }
        try fh.seek(toOffset: UInt64(offset))

        fm.createFile(atPath: outputURL.path, contents: nil)
        let out = try FileHandle(forWritingTo: outputURL)
        defer { try? out.close() }

        var remaining = length
        let chunkSize = 1024 * 1024
        while remaining > 0 {
            let toRead = Int(min(remaining, Int64(chunkSize)))
            guard let chunk = try fh.read(upToCount: toRead), !chunk.isEmpty else { break }
            try out.write(contentsOf: chunk)
            remaining -= Int64(chunk.count)
        }
    }

    private static func validateMp4Box(fileHandle: FileHandle, offset: Int64, fileSize: Int64) -> Bool {
        guard offset >= 0 && offset + 12 <= fileSize else { return false }
        do {
            try fileHandle.seek(toOffset: UInt64(offset))
            guard let box = try fileHandle.read(upToCount: 12), box.count == 12 else { return false }
            let boxType = String(data: box[4..<8], encoding: .ascii)
            guard boxType == "ftyp" else { return false }
            let brand = String(data: box[8..<12], encoding: .ascii) ?? ""
            return brand.hasPrefix("mp4") || brand.hasPrefix("isom") || brand.hasPrefix("qt") || brand.hasPrefix("M4V") || brand.hasPrefix("avif") == false
        } catch {
            return false
        }
    }

    private static func extractFirstXMP(from data: Data) -> String? {
        let startMarker = Data("<x:xmpmeta".utf8)
        let endMarker = Data("</x:xmpmeta>".utf8)
        guard let s = data.range(of: startMarker),
              let e = data.range(of: endMarker, in: s.lowerBound..<data.endIndex) else {
            return nil
        }
        return String(data: data[s.lowerBound..<e.upperBound], encoding: .utf8)
    }

    private static func firstRegexCapture(in text: String, pattern: String) -> String? {
        guard let rx = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = rx.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges >= 2,
              let capRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[capRange])
    }

    // MARK: - Package Ultra HDR JPEG + MP4 into Xiaomi / Google Motion Photo JPG

    /// Inserts Google/Xiaomi Container:Directory XMP into the Primary JPEG header,
    /// preserves ISO 21496-1 Gain Map (fixing MPF Image 2 DataOffset accurately!),
    /// and appends the MP4 stream cleanly.
    static func packageMotionPhoto(request: PackageMotionRequest) throws {
        let jpegData = try Data(contentsOf: URL(fileURLWithPath: request.jpegPath))
        let mp4Data = try Data(contentsOf: URL(fileURLWithPath: request.mp4Path))
        guard jpegData.count > 4, jpegData[0] == 0xFF, jpegData[1] == 0xD8 else {
            throw NSError(domain: "Yohaku", code: 10, userInfo: [NSLocalizedDescriptionKey: "Invalid JPEG input"])
        }

        // Split JPEG into Primary JPEG (up to first EOI that ends Primary) and Trailing GainMap JPEG (if any)
        let splitIndex = findPrimaryJpegEnd(in: jpegData) ?? jpegData.count
        let primaryOrig = Data(jpegData[0..<splitIndex])
        let gainMapData = splitIndex < jpegData.count ? Data(jpegData[splitIndex..<jpegData.count]) : Data()
        let hasGainMap = gainMapData.count > 4 && gainMapData[0] == 0xFF && gainMapData[1] == 0xD8

        let tsUs = request.presentationTimestampUs ?? 0
        let xmpPayload = buildMotionPhotoXMP(
            hasGainMap: hasGainMap,
            gainMapLength: gainMapData.count,
            mp4Length: mp4Data.count,
            presentationTimestampUs: tsUs
        )
        let xmpSegment = buildAPP1XMPSegment(xmp: xmpPayload)

        // Rebuild Primary JPEG: walk marker segments before SOS, remove any conflicting Google MotionPhoto XMP APP1,
        // insert our fresh XMP APP1 right after SOI (or after APP0), keep APP2 MPF segment untouched until we patch its offset!
        var headerSegments: [(marker: UInt8, data: Data)] = []
        var pos = 2
        var sosOffset: Int? = nil

        while pos + 1 < primaryOrig.count {
            if primaryOrig[pos] != 0xFF { break }
            // Skip fill bytes
            while pos < primaryOrig.count && primaryOrig[pos] == 0xFF { pos += 1 }
            if pos >= primaryOrig.count { break }
            let marker = primaryOrig[pos]
            pos += 1
            if marker == 0xDA { // SOS
                sosOffset = pos - 2
                break
            }
            if marker == 0xD9 { break } // EOI
            if marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) {
                headerSegments.append((marker, Data()))
                continue
            }
            guard pos + 2 <= primaryOrig.count else { break }
            let segLen = Int(primaryOrig[pos]) << 8 | Int(primaryOrig[pos + 1])
            guard segLen >= 2 && pos + segLen <= primaryOrig.count else { break }
            let segData = Data(primaryOrig[pos..<(pos + segLen)]) // includes 2-byte length
            pos += segLen

            // Drop existing XMP packet containing Container:Directory or GCamera:MotionPhoto to avoid duplicates
            if marker == 0xE1 {
                let xmpPrefix = Data("http://ns.adobe.com/xap/1.0/\0".utf8)
                if segData.count > 2 + xmpPrefix.count && segData.subdata(in: 2..<(2 + xmpPrefix.count)) == xmpPrefix {
                    let body = String(data: segData[(2 + xmpPrefix.count)...], encoding: .utf8) ?? ""
                    if body.contains("Container:Directory") || body.contains("MotionPhoto") || body.contains("MicroVideo") {
                        continue
                    }
                }
            }
            headerSegments.append((marker, segData))
        }

        guard let entropyStart = sosOffset else {
            throw NSError(domain: "Yohaku", code: 11, userInfo: [NSLocalizedDescriptionKey: "Could not locate SOS marker in JPEG"])
        }

        let entropyAndEnd = Data(primaryOrig[entropyStart..<primaryOrig.count])

        var newPrimary = Data()
        newPrimary.append(contentsOf: [0xFF, 0xD8])

        var insertedXMP = false
        var mpfSegmentOffsetInNew: Int? = nil

        for (marker, segData) in headerSegments {
            if !insertedXMP && marker != 0xE0 {
                newPrimary.append(xmpSegment)
                insertedXMP = true
            }
            if marker == 0xE2 {
                let mpfHeader = Data("MPF\0".utf8)
                if segData.count > 6 && segData.subdata(in: 2..<6) == mpfHeader {
                    mpfSegmentOffsetInNew = newPrimary.count
                }
            }
            newPrimary.append(contentsOf: [0xFF, marker])
            newPrimary.append(segData)
        }
        if !insertedXMP {
            newPrimary.append(xmpSegment)
        }
        newPrimary.append(entropyAndEnd)

        // Patch MPF Image 2 DataOffset so GainMap stays 100% readable by CoreImage / iOS / Android / Chrome!
        if hasGainMap, let mpfSegStart = mpfSegmentOffsetInNew {
            let mpfTiffStart = mpfSegStart + 2 + 2 + 4 // FF E2 + len(2) + "MPF\0"(4)
            let newGainMapStart = newPrimary.count
            patchMPFOffsets(data: &newPrimary, mpfTiffStart: mpfTiffStart, oldPrimaryLen: primaryOrig.count, newPrimaryLen: newGainMapStart)
        }

        // Write combined file: [Primary JPEG] + [GainMap JPEG] + [MP4]
        let outURL = URL(fileURLWithPath: request.outputPath)
        try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var finalData = Data(capacity: newPrimary.count + gainMapData.count + mp4Data.count)
        finalData.append(newPrimary)
        if hasGainMap {
            finalData.append(gainMapData)
        }
        finalData.append(mp4Data)
        try finalData.write(to: outURL, options: .atomic)
    }

    /// Finds the exact byte position immediately after the Primary JPEG's EOI (where GainMap JPEG SOI begins)
    /// Uses MPF table if available (most exact!), otherwise walks JPEG markers/scan properly.
    private static func findPrimaryJpegEnd(in data: Data) -> Int? {
        // First try APP2 MPF\0 table — Image 2 entry gives exact offset relative to TIFF header!
        var pos = 2
        while pos + 3 < data.count && data[pos] == 0xFF {
            let marker = data[pos + 1]
            if marker == 0xDA || marker == 0xD9 { break }
            let segLen = Int(data[pos + 2]) << 8 | Int(data[pos + 3])
            if segLen < 2 || pos + 2 + segLen > data.count { break }
            if marker == 0xE2 && segLen > 24 {
                let mpfTag = Data("MPF\0".utf8)
                if data.subdata(in: (pos + 4)..<(pos + 8)) == mpfTag {
                    let tiffStart = pos + 8
                    if let off = readMPFImage2Offset(data: data, tiffStart: tiffStart) {
                        let abs = tiffStart + Int(off)
                        if abs > 0 && abs + 2 <= data.count && data[abs] == 0xFF && data[abs + 1] == 0xD8 {
                            return abs
                        }
                    }
                }
            }
            pos += 2 + segLen
        }

        // Fallback: scan for second SOI (FF D8 FF) after EOI (FF D9)
        let eoi = Data([0xFF, 0xD9, 0xFF, 0xD8])
        if let r = data.range(of: eoi) {
            return r.lowerBound + 2
        }
        return nil
    }

    private static func readU16(_ d: Data, _ i: Int, littleEndian: Bool) -> UInt16 {
        guard i + 2 <= d.count else { return 0 }
        let b0 = UInt16(d[i])
        let b1 = UInt16(d[i + 1])
        return littleEndian ? (b0 | (b1 << 8)) : ((b0 << 8) | b1)
    }

    private static func readU32(_ d: Data, _ i: Int, littleEndian: Bool) -> UInt32 {
        guard i + 4 <= d.count else { return 0 }
        let b0 = UInt32(d[i])
        let b1 = UInt32(d[i + 1])
        let b2 = UInt32(d[i + 2])
        let b3 = UInt32(d[i + 3])
        return littleEndian
            ? (b0 | (b1 << 8) | (b2 << 16) | (b3 << 24))
            : ((b0 << 24) | (b1 << 16) | (b2 << 8) | b3)
    }

    private static func writeU32(_ d: inout Data, _ i: Int, value: UInt32, littleEndian: Bool) {
        guard i + 4 <= d.count else { return }
        if littleEndian {
            d[i] = UInt8(value & 0xFF)
            d[i + 1] = UInt8((value >> 8) & 0xFF)
            d[i + 2] = UInt8((value >> 16) & 0xFF)
            d[i + 3] = UInt8((value >> 24) & 0xFF)
        } else {
            d[i] = UInt8((value >> 24) & 0xFF)
            d[i + 1] = UInt8((value >> 16) & 0xFF)
            d[i + 2] = UInt8((value >> 8) & 0xFF)
            d[i + 3] = UInt8(value & 0xFF)
        }
    }

    private static func readMPFImage2Offset(data: Data, tiffStart: Int) -> UInt32? {
        guard tiffStart + 8 <= data.count else { return nil }
        let le: Bool
        if data[tiffStart] == 0x49 && data[tiffStart + 1] == 0x49 { le = true }
        else if data[tiffStart] == 0x4D && data[tiffStart + 1] == 0x4D { le = false }
        else { return nil }

        let ifdRel = Int(readU32(data, tiffStart + 4, littleEndian: le))
        let ifdPos = tiffStart + ifdRel
        guard ifdPos + 2 <= data.count else { return nil }
        let count = Int(readU16(data, ifdPos, littleEndian: le))

        var numImages = 0
        var entryTableRel = 0
        for i in 0..<count {
            let e = ifdPos + 2 + i * 12
            guard e + 12 <= data.count else { break }
            let tag = readU16(data, e, littleEndian: le)
            if tag == 0xB001 { // NumberOfImages
                numImages = Int(readU32(data, e + 8, littleEndian: le))
            } else if tag == 0xB002 { // MPEntry
                entryTableRel = Int(readU32(data, e + 8, littleEndian: le))
            }
        }
        guard numImages >= 2, entryTableRel > 0 else { return nil }
        let img2Entry = tiffStart + entryTableRel + 16 // entry 0 is Primary (16B), entry 1 is GainMap
        guard img2Entry + 12 <= data.count else { return nil }
        return readU32(data, img2Entry + 8, littleEndian: le)
    }

    private static func patchMPFOffsets(data: inout Data, mpfTiffStart: Int, oldPrimaryLen: Int, newPrimaryLen: Int) {
        let delta = newPrimaryLen - oldPrimaryLen
        guard delta != 0, mpfTiffStart + 8 <= data.count else { return }
        let le: Bool
        if data[mpfTiffStart] == 0x49 && data[mpfTiffStart + 1] == 0x49 { le = true }
        else if data[mpfTiffStart] == 0x4D && data[mpfTiffStart + 1] == 0x4D { le = false }
        else { return }

        let ifdRel = Int(readU32(data, mpfTiffStart + 4, littleEndian: le))
        let ifdPos = mpfTiffStart + ifdRel
        guard ifdPos + 2 <= data.count else { return }
        let count = Int(readU16(data, ifdPos, littleEndian: le))

        var numImages = 0
        var entryTableRel = 0
        for i in 0..<count {
            let e = ifdPos + 2 + i * 12
            guard e + 12 <= data.count else { break }
            let tag = readU16(data, e, littleEndian: le)
            if tag == 0xB001 {
                numImages = Int(readU32(data, e + 8, littleEndian: le))
            } else if tag == 0xB002 {
                entryTableRel = Int(readU32(data, e + 8, littleEndian: le))
            }
        }

        // Update Primary image size (entry 0, bytes 4..7) AND non-zero offsets for subsequent images (entry 1..N-1)
        if entryTableRel > 0 {
            let base = mpfTiffStart + entryTableRel
            if numImages >= 1 && base + 8 <= data.count {
                writeU32(&data, base + 4, value: UInt32(newPrimaryLen), littleEndian: le)
            }
            for idx in 1..<numImages {
                let entryPos = base + idx * 16
                guard entryPos + 12 <= data.count else { break }
                let oldOff = readU32(data, entryPos + 8, littleEndian: le)
                if oldOff > 0 {
                    let updated = Int64(oldOff) + Int64(delta)
                    if updated >= 0 {
                        writeU32(&data, entryPos + 8, value: UInt32(updated), littleEndian: le)
                    }
                }
            }
        }
    }

    private static func buildMotionPhotoXMP(
        hasGainMap: Bool,
        gainMapLength: Int,
        mp4Length: Int,
        presentationTimestampUs: Int64
    ) -> String {
        let gainMapEntry = hasGainMap ? """
          <rdf:li rdf:parseType="Resource">
            <Container:Item
              Item:Mime="image/jpeg"
              Item:Semantic="GainMap"
              Item:Length="\(gainMapLength)"
              Item:Padding="0"/>
          </rdf:li>
""" : ""

        let hdrAttr = hasGainMap ? "\n      hdrgm:Version=\"1.0\"" : ""
        let hdrNs = hasGainMap ? "\n        xmlns:hdrgm=\"http://ns.adobe.com/hdr-gain-map/1.0/\"" : ""

        return """
<x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="Adobe XMP Core 5.1.0-jc003">
  <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
    <rdf:Description rdf:about=""\(hdrNs)
        xmlns:GCamera="http://ns.google.com/photos/1.0/camera/"
        xmlns:Container="http://ns.google.com/photos/1.0/container/"
        xmlns:Item="http://ns.google.com/photos/1.0/container/item/"\(hdrAttr)
      GCamera:MotionPhoto="1"
      GCamera:MotionPhotoVersion="1"
      GCamera:MotionPhotoPresentationTimestampUs="\(presentationTimestampUs)">
      <Container:Directory>
        <rdf:Seq>
          <rdf:li rdf:parseType="Resource">
            <Container:Item
              Item:Mime="image/jpeg"
              Item:Semantic="Primary"/>
          </rdf:li>
\(gainMapEntry)          <rdf:li rdf:parseType="Resource">
            <Container:Item
              Item:Mime="video/mp4"
              Item:Semantic="MotionPhoto"
              Item:Length="\(mp4Length)"
              Item:Padding="0"/>
          </rdf:li>
        </rdf:Seq>
      </Container:Directory>
    </rdf:Description>
  </rdf:RDF>
</x:xmpmeta>
"""
    }

    private static func buildAPP1XMPSegment(xmp: String) -> Data {
        let prefix = Data("http://ns.adobe.com/xap/1.0/\0".utf8)
        let body = Data(xmp.utf8)
        let payloadLen = prefix.count + body.count + 2
        var seg = Data(capacity: payloadLen + 2)
        seg.append(contentsOf: [0xFF, 0xE1])
        seg.append(UInt8((payloadLen >> 8) & 0xFF))
        seg.append(UInt8(payloadLen & 0xFF))
        seg.append(prefix)
        seg.append(body)
        return seg
    }

    // MARK: - Package Apple Live Photo Single File (.livp = uncompressed ZIP of .heic/.jpg + .mov)

    static func packageAppleLivePhoto(request: PackageAppleLiveRequest) async throws {
        let assetId = request.assetIdentifier ?? UUID().uuidString.uppercased()
        let srcStillURL = URL(fileURLWithPath: request.stillPath)
        let srcMovURL = URL(fileURLWithPath: request.movPath)
        let dstLivpURL = URL(fileURLWithPath: request.outputLivpPath)
        let fm = FileManager.default

        let useJpeg = (request.stillFormat?.lowercased() == "jpeg" || request.stillFormat?.lowercased() == "jpg")
        let stillUTType: UTType = useJpeg ? .jpeg : .heic
        let stillExt = useJpeg ? "jpg" : "heic"

        let stageDir = fm.temporaryDirectory.appendingPathComponent("yohaku_livp_\(UUID().uuidString)")
        try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stageDir) }

        // Use a clean matching base stem inside the .livp archive (Apple Photos pairs by ContentIdentifier + stem)
        let rawBase = dstLivpURL.deletingPathExtension().lastPathComponent
        let cleanStem = rawBase.isEmpty ? "IMG_LIVE" : rawBase
        let stagedStillURL = stageDir.appendingPathComponent("\(cleanStem).\(stillExt)")
        let stagedMovURL = stageDir.appendingPathComponent("\(cleanStem).mov")

        try fm.createDirectory(at: dstLivpURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        // 1. Rewrite HEIC or JPEG adding MakerApple["17"] = assetId while 100% preserving ISO 21496-1 Gain Map!
        // Verified: CGImageDestinationAddImageFromSource preserves ISO Gain Map on BOTH HEIC and JPEG,
        // whereas CGImageDestinationCopyImageSource fails with MakerApple dicts and falls back lossily!
        guard let imageSource = CGImageSourceCreateWithURL(srcStillURL as CFURL, nil) else {
            throw NSError(domain: "Yohaku", code: 20, userInfo: [NSLocalizedDescriptionKey: "Cannot open Live Photo cover source"])
        }
        guard let dest = CGImageDestinationCreateWithURL(
            stagedStillURL as CFURL,
            stillUTType.identifier as CFString,
            1,
            nil
        ) else {
            throw NSError(domain: "Yohaku", code: 21, userInfo: [NSLocalizedDescriptionKey: "Cannot create Live Photo cover destination"])
        }
        var props = (CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [String: Any]) ?? [:]
        var appleDict = (props[kCGImagePropertyMakerAppleDictionary as String] as? [String: Any]) ?? [:]
        appleDict["17"] = assetId
        props[kCGImagePropertyMakerAppleDictionary as String] = appleDict
        props[kCGImageDestinationPreserveGainMap as String] = true
        props[kCGImageDestinationLossyCompressionQuality as String] = max(0.75, min(1.0, request.quality ?? 0.94))

        CGImageDestinationAddImageFromSource(dest, imageSource, 0, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "Yohaku", code: 23, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize Live Photo cover with preserved HDR Gain Map"])
        }

        // 2. Remux MOV adding QuickTime content.identifier + creationDate + properly timed still-image-time track
        let asset = AVURLAsset(url: srcMovURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw NSError(domain: "Yohaku", code: 24, userInfo: [NSLocalizedDescriptionKey: "No video track found for Apple Live Photo"])
        }
        let duration = try await asset.load(.duration)

        let reader = try AVAssetReader(asset: asset)
        let readerOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
        readerOutput.alwaysCopiesSampleData = false
        reader.add(readerOutput)

        let writer = try AVAssetWriter(outputURL: stagedMovURL, fileType: .mov)

        // Content identifier + creation date metadata
        let idItem = AVMutableMetadataItem()
        idItem.keySpace = .quickTimeMetadata
        idItem.key = AVMetadataKey.quickTimeMetadataKeyContentIdentifier as (NSCopying & NSObjectProtocol)
        idItem.value = assetId as (NSCopying & NSObjectProtocol)
        idItem.dataType = kCMMetadataBaseDataType_UTF8 as String

        let dateItem = AVMutableMetadataItem()
        dateItem.keySpace = .quickTimeMetadata
        dateItem.key = AVMetadataKey.quickTimeMetadataKeyCreationDate as (NSCopying & NSObjectProtocol)
        let isoFmt = ISO8601DateFormatter()
        dateItem.value = isoFmt.string(from: Date()) as (NSCopying & NSObjectProtocol)
        dateItem.dataType = kCMMetadataBaseDataType_UTF8 as String

        writer.metadata = [idItem, dateItem]

        let formatDescriptions = try await videoTrack.load(.formatDescriptions)
        let videoWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: formatDescriptions.first)
        videoWriterInput.expectsMediaDataInRealTime = false
        videoWriterInput.transform = try await videoTrack.load(.preferredTransform)
        writer.add(videoWriterInput)

        // Timed still-image-time metadata track (required by macOS/iOS Photos for Live Photo recognition)
        let spec: [String: Any] = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: "mdta/com.apple.quicktime.still-image-time",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_SInt8 as String,
        ]
        var metaDesc: CMFormatDescription?
        CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault,
            metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [spec] as CFArray,
            formatDescriptionOut: &metaDesc
        )
        let metaInput = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: metaDesc)
        metaInput.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metaInput)
        writer.add(metaInput)

        guard reader.startReading() else {
            throw reader.error ?? NSError(domain: "Yohaku", code: 241, userInfo: [NSLocalizedDescriptionKey: "AVAssetReader failed to start"])
        }
        guard writer.startWriting() else {
            throw writer.error ?? NSError(domain: "Yohaku", code: 242, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed to start"])
        }
        writer.startSession(atSourceTime: .zero)

        let stillTime = CMTime(seconds: max(0.0, request.stillTimeSec ?? 0.0), preferredTimescale: 600)
        let stillItem = AVMutableMetadataItem()
        stillItem.keySpace = .quickTimeMetadata
        stillItem.key = "com.apple.quicktime.still-image-time" as (NSCopying & NSObjectProtocol)
        stillItem.value = NSNumber(value: Int8(0))
        stillItem.dataType = kCMMetadataBaseDataType_SInt8 as String
        let stillRange = CMTimeRange(start: stillTime, duration: CMTime(value: 20, timescale: 600))
        let stillGroup = AVTimedMetadataGroup(items: [stillItem], timeRange: stillRange)

        // Stream video samples and timed metadata concurrently on dedicated queues
        let vidQueue = DispatchQueue(label: "yohaku.applelive.video")
        let metaQueue = DispatchQueue(label: "yohaku.applelive.meta")

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var metaDone = false
            var vidDone = false
            let lock = NSLock()
            func finishOne(_ isMeta: Bool) {
                lock.lock()
                if isMeta { metaDone = true } else { vidDone = true }
                let bothDone = metaDone && vidDone
                lock.unlock()
                if bothDone { cont.resume() }
            }

            metaInput.requestMediaDataWhenReady(on: metaQueue) {
                var appended = false
                if metaInput.isReadyForMoreMediaData {
                    appended = adaptor.append(stillGroup)
                }
                if appended {
                    metaInput.markAsFinished()
                    finishOne(true)
                }
            }

            videoWriterInput.requestMediaDataWhenReady(on: vidQueue) {
                while videoWriterInput.isReadyForMoreMediaData {
                    if let sample = readerOutput.copyNextSampleBuffer() {
                        videoWriterInput.append(sample)
                    } else {
                        videoWriterInput.markAsFinished()
                        finishOne(false)
                        return
                    }
                }
            }
        }
        _ = duration
        await writer.finishWriting()
        if writer.status != .completed {
            throw writer.error ?? NSError(domain: "Yohaku", code: 25, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed finalizing Live Photo MOV"])
        }

        // 3. Package into ONE single uncompressed store-mode .livp archive (no loose .mov clutter!)
        if fm.fileExists(atPath: dstLivpURL.path) {
            try fm.removeItem(at: dstLivpURL)
        }
        let zipProc = Process()
        zipProc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zipProc.arguments = ["-0", "-j", "-q", dstLivpURL.path, stagedStillURL.path, stagedMovURL.path]
        try zipProc.run()
        zipProc.waitUntilExit()
        guard zipProc.terminationStatus == 0, fm.fileExists(atPath: dstLivpURL.path) else {
            throw NSError(domain: "Yohaku", code: 26, userInfo: [NSLocalizedDescriptionKey: "Failed to create .livp archive (zip exit \(zipProc.terminationStatus))"])
        }
    }

    // MARK: - One-click import of a .livp package into macOS Photos app as a single HDR Live Photo

    static func importLivePhotoToPhotos(livpPath: String) async throws {
        let livpURL = URL(fileURLWithPath: livpPath)
        let fm = FileManager.default
        guard fm.fileExists(atPath: livpURL.path) else {
            throw NSError(domain: "Yohaku", code: 30, userInfo: [NSLocalizedDescriptionKey: "未找到 .livp 文件"])
        }

        let unzipDir = fm.temporaryDirectory.appendingPathComponent("yohaku_import_\(UUID().uuidString)")
        try fm.createDirectory(at: unzipDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: unzipDir) }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        proc.arguments = ["-q", "-o", livpURL.path, "-d", unzipDir.path]
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw NSError(domain: "Yohaku", code: 31, userInfo: [NSLocalizedDescriptionKey: "解压 .livp 失败"])
        }

        let contents = try fm.contentsOfDirectory(at: unzipDir, includingPropertiesForKeys: nil)
        guard let stillURL = contents.first(where: { ["heic", "heif", "jpg", "jpeg"].contains($0.pathExtension.lowercased()) }),
              let movURL = contents.first(where: { $0.pathExtension.lowercased() == "mov" }) else {
            throw NSError(domain: "Yohaku", code: 32, userInfo: [NSLocalizedDescriptionKey: ".livp 中缺少静图或实况视频"])
        }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw NSError(domain: "Yohaku", code: 33, userInfo: [NSLocalizedDescriptionKey: "未授予访问「照片」权限，请在 系统设置 → 隐私与安全性 → 照片 中允许后重试"])
        }

        try await PHPhotoLibrary.shared().performChanges {
            let req = PHAssetCreationRequest.forAsset()
            let photoOpts = PHAssetResourceCreationOptions()
            photoOpts.shouldMoveFile = false
            req.addResource(with: .photo, fileURL: stillURL, options: photoOpts)
            let vidOpts = PHAssetResourceCreationOptions()
            vidOpts.shouldMoveFile = false
            req.addResource(with: .pairedVideo, fileURL: movURL, options: vidOpts)
        }
    }
}

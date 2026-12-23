import Foundation
import AVFoundation
import ImageIO
import CoreMedia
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

    // MARK: - Package Apple Live Photo Pair (.heic + .mov with shared ContentIdentifier + still-image-time)

    static func packageAppleLivePhoto(request: PackageAppleLiveRequest) async throws {
        let assetId = request.assetIdentifier ?? UUID().uuidString.uppercased()
        let srcHeicURL = URL(fileURLWithPath: request.heicPath)
        let dstHeicURL = URL(fileURLWithPath: request.outputHeicPath)
        let srcMovURL = URL(fileURLWithPath: request.movPath)
        let dstMovURL = URL(fileURLWithPath: request.outputMovPath)

        try FileManager.default.createDirectory(at: dstHeicURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dstMovURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        // 1. Rewrite HEIC adding Apple MakerNote tag "17" = assetId while preserving HDR GainMap!
        guard let imageSource = CGImageSourceCreateWithURL(srcHeicURL as CFURL, nil) else {
            throw NSError(domain: "Yohaku", code: 20, userInfo: [NSLocalizedDescriptionKey: "Cannot open HEIC source"])
        }
        guard let dest = CGImageDestinationCreateWithURL(
            dstHeicURL as CFURL,
            UTType.heic.identifier as CFString,
            1,
            nil
        ) else {
            throw NSError(domain: "Yohaku", code: 21, userInfo: [NSLocalizedDescriptionKey: "Cannot create HEIC destination"])
        }
        var props = (CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [String: Any]) ?? [:]
        var appleDict = (props[kCGImagePropertyMakerAppleDictionary as String] as? [String: Any]) ?? [:]
        appleDict["17"] = assetId
        props[kCGImagePropertyMakerAppleDictionary as String] = appleDict

        var opts: [CFString: Any] = [
            kCGImageDestinationPreserveGainMap: true,
            kCGImagePropertyMakerAppleDictionary: appleDict
        ]
        if let exif = props[kCGImagePropertyExifDictionary as String] {
            opts[kCGImagePropertyExifDictionary] = exif
        }
        var error: Unmanaged<CFError>?
        let ok = CGImageDestinationCopyImageSource(dest, imageSource, opts as CFDictionary, &error)
        if !ok {
            // Fallback: re-add primary image + auxiliary gainmap explicitly
            guard let cgImg = CGImageSourceCreateImageAtIndex(imageSource, 0, nil) else {
                throw NSError(domain: "Yohaku", code: 22, userInfo: [NSLocalizedDescriptionKey: "HEIC copy failed"])
            }
            CGImageDestinationAddImage(dest, cgImg, props as CFDictionary)
            if !CGImageDestinationFinalize(dest) {
                throw NSError(domain: "Yohaku", code: 23, userInfo: [NSLocalizedDescriptionKey: "HEIC finalize failed"])
            }
        }

        // 2. Remux MOV adding QuickTime content.identifier + timed still-image-time metadata track!
        if FileManager.default.fileExists(atPath: dstMovURL.path) {
            try FileManager.default.removeItem(at: dstMovURL)
        }
        let asset = AVURLAsset(url: srcMovURL)
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw NSError(domain: "Yohaku", code: 24, userInfo: [NSLocalizedDescriptionKey: "No video track found for Apple Live Photo"])
        }
        let duration = try await asset.load(.duration)

        let reader = try AVAssetReader(asset: asset)
        let readerOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
        readerOutput.alwaysCopiesSampleData = false
        reader.add(readerOutput)

        let writer = try AVAssetWriter(outputURL: dstMovURL, fileType: .mov)

        // Content identifier metadata
        let idItem = AVMutableMetadataItem()
        idItem.keySpace = .quickTimeMetadata
        idItem.key = AVMetadataKey.quickTimeMetadataKeyContentIdentifier as (NSCopying & NSObjectProtocol)
        idItem.value = assetId as (NSCopying & NSObjectProtocol)
        idItem.dataType = kCMMetadataBaseDataType_UTF8 as String
        writer.metadata = [idItem]

        let formatDescriptions = try await videoTrack.load(.formatDescriptions)
        let videoWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: formatDescriptions.first)
        videoWriterInput.expectsMediaDataInRealTime = false
        videoWriterInput.transform = try await videoTrack.load(.preferredTransform)
        writer.add(videoWriterInput)

        // Still image time metadata track (required by macOS/iOS Photos to recognize Live Photo)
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

        reader.startReading()
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        // Write still-image-time at 0.0s (first key frame matches cover HEIC)
        let stillItem = AVMutableMetadataItem()
        stillItem.keySpace = .quickTimeMetadata
        stillItem.key = "com.apple.quicktime.still-image-time" as (NSCopying & NSObjectProtocol)
        stillItem.value = NSNumber(value: Int8(0))
        stillItem.dataType = kCMMetadataBaseDataType_SInt8 as String
        let stillRange = CMTimeRange(start: .zero, duration: CMTime(value: 1, timescale: 600))
        let group = AVTimedMetadataGroup(items: [stillItem], timeRange: stillRange)
        if metaInput.isReadyForMoreMediaData {
            adaptor.append(group)
        }
        metaInput.markAsFinished()

        // Passthrough video samples
        let queue = DispatchQueue(label: "yohaku.applelive.remux")
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            videoWriterInput.requestMediaDataWhenReady(on: queue) {
                while videoWriterInput.isReadyForMoreMediaData {
                    if let sample = readerOutput.copyNextSampleBuffer() {
                        videoWriterInput.append(sample)
                    } else {
                        videoWriterInput.markAsFinished()
                        cont.resume()
                        return
                    }
                }
            }
        }
        _ = duration
        await writer.finishWriting()
        if writer.status == .failed {
            throw writer.error ?? NSError(domain: "Yohaku", code: 25, userInfo: [NSLocalizedDescriptionKey: "AVAssetWriter failed"])
        }
    }
}

import CoreImage
import CoreMedia
import Foundation
import ImageIO

// Optional v4 payload. The outer surface, generation and frame sequence are
// unchanged. A strip is usable only on the very next frame of that window.
struct PictureBand {
    private static let magic=Data("TPB1".utf8)
    static let header=8
    let top:Int
    let height:Int   // full image height, not strip height
    let jpeg:Data

    var payload:Data {
        var bytes=Self.magic
        for value in [top,height] {
            bytes.append(UInt8(value >> 8))
            bytes.append(UInt8(value & 255))
        }
        bytes.append(jpeg)
        return bytes
    }

    static func isBand(_ bytes:Data.SubSequence) -> Bool { bytes.starts(with:magic) }

    init?(top:Int,height:Int,jpeg:Data) {
        guard (2...1280).contains(height), (0..<height).contains(top), top%16==0,
              (4...ImagePacket.maxBytes-Self.header).contains(jpeg.count) else { return nil }
        self.top=top
        self.height=height
        self.jpeg=jpeg
    }

    init?(_ bytes:Data.SubSequence) {
        guard bytes.count>=Self.header+4, Self.isBand(bytes) else { return nil }
        let offset=bytes.startIndex
        func number(_ i:Int)->Int { Int(bytes[offset+i])*256+Int(bytes[offset+i+1]) }
        self.init(top:number(4),height:number(6),jpeg:Data(bytes.dropFirst(Self.header)))
    }
}

// One bounded, private BGRA snapshot per active capture on its encoder
// queue. Compare actual pixels, not dirty-rectangle hints. A skipped sample,
// different pixel layout or failed lock cannot authorize a partial image.
final class ChangedRows {
    private var last=Data()
    private var width=0, height=0

    func reset() { last=Data(); width=0; height=0 }

    func compare(_ buffer:CVPixelBuffer) -> Range<Int>? {
        guard CVPixelBufferGetPixelFormatType(buffer)==kCVPixelFormatType_32BGRA,
              CVPixelBufferLockBaseAddress(buffer,.readOnly) == kCVReturnSuccess else { reset(); return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer,.readOnly) }
        let w=CVPixelBufferGetWidth(buffer), h=CVPixelBufferGetHeight(buffer)
        let stride=CVPixelBufferGetBytesPerRow(buffer)
        guard (2...1920).contains(w), (2...1280).contains(h), stride>=4*w,
              let base=CVPixelBufferGetBaseAddress(buffer) else { reset(); return nil }
        let rowBytes=w*4
        let fresh=w != width || h != height
        if fresh { last=Data(count:rowBytes*h); width=w; height=h }
        var first=h, end=0
        last.withUnsafeMutableBytes { (out:UnsafeMutableRawBufferPointer) in
            let previous=out.baseAddress!
            for y in 0..<h {
                let src=base.advanced(by:y*stride)
                let dst=previous.advanced(by:y*rowBytes)
                if fresh || memcmp(dst,src,rowBytes) != 0 {
                    first=min(first,y)
                    end=y+1
                    memcpy(dst,src,rowBytes)
                }
            }
        }
        guard !fresh, end>first else { return nil }
        // Align to JPEG macroblocks and keep one guard block on either side.
        let lower=max(0,(first/16-1)*16)
        let upper=min(h,((end+15)/16+1)*16)
        guard (upper-lower)*3 <= h else { return nil }
        return lower..<upper
    }

    static func encode(_ rows:Range<Int>,in image:CIImage,context:CIContext,colors:CGColorSpace) -> PictureBand? {
        let extent=image.extent
        let area=CGRect(x:extent.minX,y:extent.maxY-CGFloat(rows.upperBound),width:extent.width,height:CGFloat(rows.count))
        let key=CIImageRepresentationOption(rawValue:kCGImageDestinationLossyCompressionQuality as String)
        guard extent.contains(area),
              let data=context.jpegRepresentation(of:image.cropped(to:area),colorSpace:colors,options:[key:0.8]) else { return nil }
        return PictureBand(top:rows.lowerBound,height:Int(extent.height),jpeg:data)
    }
}

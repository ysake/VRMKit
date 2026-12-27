#if canImport(RealityKit)
import CoreGraphics
import Darwin
import Foundation
import ImageIO
import RealityKit
import Testing
import VRMRealityKit

/// Run with VRMKIT_REPEAT=1 swift test -c release --filter RepeatedLoads.
/// Source pixels and geometry are generated locally. No external model is needed.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["VRMKIT_REPEAT"] == "1"))
@MainActor
struct RepeatedLoads {
    private func document(side: Int, count: Int) throws -> Data {
        var images = [[String: Any]]()
        var materials = [[String: Any]]()
        var primitives = [[String: Any]]()
        for i in 0..<count {
            let context = try #require(CGContext(data: nil, width: side, height: side,
                                                 bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.setFillColor(red: CGFloat(i+1)/CGFloat(count), green: 0.5, blue: 0.2, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            let data = NSMutableData()
            let dest = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
            CGImageDestinationAddImage(dest, try #require(context.makeImage()), nil)
            try #require(CGImageDestinationFinalize(dest))
            images.append(["uri": "data:image/png;base64," + (data as Data).base64EncodedString()])
            materials.append(["pbrMetallicRoughness": ["baseColorTexture": ["index": i]]])
            primitives.append(["attributes": ["POSITION": 0, "TEXCOORD_0": 1], "material": i])
        }
        let bytes = [Float](arrayLiteral: 0,0,0, 1,0,0, 0,1,0, 0,0, 1,0, 0,1).withUnsafeBytes { Data($0) }
        let doc: [String: Any] = [
            "asset": ["version": "2.0"], "scene": 0, "scenes": [["nodes": [0]]],
            "nodes": [["mesh": 0]], "meshes": [["primitives": primitives]],
            "buffers": [["uri": "data:application/octet-stream;base64," + bytes.base64EncodedString(), "byteLength": bytes.count]],
            "bufferViews": [["buffer": 0, "byteLength": 36], ["buffer": 0, "byteOffset": 36, "byteLength": 24]],
            "accessors": [["bufferView": 0, "componentType": 5126, "type": "VEC3", "count": 3,
                           "min": [0,0,0], "max": [1,1,0]],
                          ["bufferView": 1, "componentType": 5126, "type": "VEC2", "count": 3]],
            "images": images, "textures": (0..<count).map { ["source": $0] }, "materials": materials
        ]
        return try JSONSerialization.data(withJSONObject: doc)
    }

    @available(iOS 18.0, macOS 15.0, visionOS 2.0, *)
    @Test func repeatedLoads() async throws {
        let loader = try GLTFEntityLoader(withData: document(side: 3072, count: 5), maxTextureDimension: 768)
        var instances = [GLTFEntity]()
        for index in 1...8 {
            let start = ContinuousClock.now
            let entity = try await loader.loadEntity()
            let elapsed = ContinuousClock.now - start
            #expect(!instances.contains { $0 === entity })
            instances.append(entity)
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            print("load", index, elapsed, "process peak bytes including fixture generation", usage.ru_maxrss)
        }
    }
}
#endif

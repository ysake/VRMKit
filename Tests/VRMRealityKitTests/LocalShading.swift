#if os(macOS)
import Foundation
import RealityKit
import Testing
import VRMTestSupport
@testable import VRMRealityKit

/// Opt in on a local Metal-capable Mac. Never fetch or include a user model in the test bundle.
@MainActor @Suite struct LocalShading {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["VRMKIT_CAPTURE"] != nil))
    func capture() async throws {
        guard #available(macOS 15.0, *) else { return }
        let env = ProcessInfo.processInfo.environment
        let directory = URL(fileURLWithPath: try #require(env["VRMKIT_CAPTURE"]))
        let data = try GLTFSampleAsset.simpleTexture.rewritingJSON { json in
            json["materials"] = [[
                "pbrMetallicRoughness": ["baseColorFactor": [0.787412,0.263273,0.033105,1]],
                "extensions": ["VRMC_materials_mtoon":[
                    "specVersion":"1.0", "shadeColorFactor":[0.100482,0.039682,0.019607],
                    "shadingToonyFactor":0.9, "shadingShiftFactor":0
                ]]
            ]]
            json["extensionsUsed"] = ["VRMC_materials_mtoon"]
        }
        func first(_ e:Entity) -> (any Material)? {
            if let m = e.components[ModelComponent.self]?.materials.first { return m }
            for c in e.children { if let m = first(c) {return m} }
            return nil
        }
        let light = simd_normalize(SIMD3<Float>(-0.8,0.5,0.3))
        let paths: [(String, [any GLTFMaterialShader])] = [("metal",[MToonShader()])]
        for (name, shaders) in paths {
            let loader = try GLTFEntityLoader(withData:data,rootDirectory:GLTFSampleAsset.simpleTexture.rootDirectory,
                shaders:shaders,outputColorSpace:.sRGB,compensatesToneMapping:false)
            let loaded = try await loader.loadEntity()
            loaded.setMToonLighting(direction: light,color:.one,ambient:.zero)
            let material = try #require(first(loaded))
            try #require(name == "metal" ? material is CustomMaterial : material is ShaderGraphMaterial)
            let sphere = ModelEntity(mesh:.generateSphere(radius:0.64), materials:[material])
            try save(sphere, to:directory.appendingPathComponent(name+"-toon.png"))
            if let path = env["VRMKIT_MODEL"] {
                let loader = try VRMEntityLoader(withURL:URL(fileURLWithPath:path),shaders:shaders,
                    outputColorSpace:.sRGB,compensatesToneMapping:false,preparesFirstPerson:false)
                let actor = try await loader.loadEntity()
                actor.isAutomaticUpdateEnabled = false
                actor.setMToonLighting(direction:light,color:.one,ambient:.zero)
                actor.position.y = -0.75
                try save(actor,to:directory.appendingPathComponent(name+"-avatar-normal.png"))
            }
        }
    }
    @available(macOS 15.0, *)
    func save(_ entity:Entity,to url: URL) throws {
        let pixels = try OffscreenRenderer.renderPerspective(entity,size:640,distance:3,fieldOfViewInDegrees:34)
        func encode(_ v:Float)->UInt8 {
            let c = v/255
            return UInt8(clamping:Int((255 * (c <= 0.0031308 ? 12.92*c : 1.055*pow(c,1/2.4)-0.055)).rounded()))
        }
        try #require(pixels.joined().contains { $0.max() > 32 })
        try OffscreenRenderer.makeTexturePNG(size:640) { y,x in
            let p=pixels[y][x]
            return SIMD3(encode(p.x),encode(p.y),encode(p.z))
        }.write(to:url)
    }
}
#endif

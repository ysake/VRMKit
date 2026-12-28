#if canImport(RealityKit)
  import Foundation
  import RealityKit
  import VRMKit

  /// Optional MaterialX path. Construct once and share its templates across loaders.
  /// Does not claim required extensions. The graph covers the surface pass.
  @available(iOS 18.0, macOS 15.0, visionOS 2.0, *)
  @MainActor public final class GraphMToonShader: GLTFMaterialShader {
    private let opaque: ShaderGraphMaterial
    private let transparent: ShaderGraphMaterial

    private let mappedOpaque: ShaderGraphMaterial?
    private let mappedTransparent: ShaderGraphMaterial?

    private let hull: ShaderGraphMaterial?
    private let screenHeight: Float?

    /// Set the height in metres at the subject plane only for a fixed perspective
    /// camera. Leave nil to skip screen-relative outlines on moving cameras.
    public init(screenHeightInMeters: Float? = nil) async throws {
      screenHeight = screenHeightInMeters
      hull = try? await ShaderGraphMaterial(
        named: "/Toon", from: ToonGraph.source(transparent: false, outline: true))
      opaque = try await ShaderGraphMaterial(
        named: "/Toon", from: ToonGraph.source(transparent: false))
      transparent = try await ShaderGraphMaterial(
        named: "/Toon", from: ToonGraph.source(transparent: true))
      mappedOpaque = try? await ShaderGraphMaterial(
        named: "/Toon", from: ToonGraph.source(transparent: false, normalMap: true))
      mappedTransparent = try? await ShaderGraphMaterial(
        named: "/Toon", from: ToonGraph.source(transparent: true, normalMap: true))
    }

    public func makeMaterial(for context: GLTFMaterialShaderContext) throws -> GLTFShadedMaterial? {
      guard case .supported(let d) = try context.mtoonResolution() else { return nil }
      var m = d.alphaMode == .OPAQUE ? opaque : transparent
      if let normal = d.normalTexture {
        if let mapped = d.alphaMode == .OPAQUE ? mappedOpaque : mappedTransparent {
          m = mapped
          let texture = try context.materialTexture(withTextureIndex: normal.index, semantic: .raw)
          try m.setParameter(name: "Normal", value: .texture(texture))
          try m.setParameter(name: "NormalScale", value: .float(d.normalScale))
        } else {
          context.logOnce("graph-normal", "Normal mapping unavailable on this renderer.")
        }
      }
      switch d.cullMode {
      case .front: m.faceCulling = .front
      case .back: m.faceCulling = .back
      case .none: m.faceCulling = .none
      }
      if d.alphaMode != .OPAQUE {
        try m.setParameter(name: "Cutoff", value: .float(d.alphaCutoff))
        try m.setParameter(name: "Cutout", value: .float(d.alphaMode == .MASK ? 1 : 0))
        m.writesDepth = d.alphaMode == .MASK || d.transparentWithZWrite
      }
      let slots: [(String, GLTFSampledTexture?)] = [
        ("Base", d.baseColorTexture), ("Shade", d.shadeMultiplyTexture), ("Cap", d.matcapTexture),
        ("Emit", d.emissiveTexture), ("RimMap", d.rimMultiplyTexture),
        ("ShiftMap", d.shadingShiftTexture), ("Mask", d.uvAnimationMaskTexture),
      ]
      for (name, texture) in slots {
        guard let texture else { continue }
        let data = name == "ShiftMap" || name == "Mask"
        let resolved = try context.materialTexture(
          withTextureIndex: texture.index, semantic: data ? .raw : .color)
        try m.setParameter(name: name, value: .texture(resolved))
      }
      let transform = context.selectedUVTransform(for: d.uvAccessedTextures)
      var params = MToonMaterialParameters(d, userRowCount: 0)
      params.setTextureTransform(
        scale: transform.scale, offset: transform.offset, rotation: transform.rotation)
      let initial = params
      try Self.write(initial, to: &m)
      var result = GLTFShadedMaterial(
        material: m,
        renderQueue: context.renderQueue(
          alphaMode: d.alphaMode,
          transparentWithZWrite: d.transparentWithZWrite, offset: d.renderQueueOffsetNumber),
        makeAnimatableState: { MToonAnimatableMaterialState(parameters: initial, graph: true) })
      guard d.hasOutline else { return result }
      let scale: Float? = d.outlineWidthMode == .screenCoordinates ? screenHeight : 1
      guard var outline = hull, let scale, scale.isFinite, scale > 0, d.alphaMode == .OPAQUE else {
        context.logOnce(
          "graph-outline",
          "Skipping unavailable or transparent outline, or missing screen calibration.")
        return result
      }
      outline.faceCulling = .front
      try outline.setParameter(name: "Width", value: .float(scale * d.outlineWidthFactor))
      try outline.setParameter(name: "Budget", value: .float(65504))
      if let width = d.outlineWidthMultiplyTexture {
        let texture = try context.materialTexture(withTextureIndex: width.index, semantic: .raw)
        try outline.setParameter(name: "WidthMap", value: .texture(texture))
      }
      try Self.write(initial, to: &outline)
      var pass = GLTFShadedMaterial.Pass(material: outline, name: MToonShader.outlinePassName)
      pass.applyBoundsBudget = { material, budget in
        guard var graph = material as? ShaderGraphMaterial, budget > 0 else { return material }
        try? graph.setParameter(name: "Budget", value: .float(budget))
        return graph
      }
      result.additionalPasses = [pass]
      return result
    }

    static func write(_ p: MToonMaterialParameters, to m: inout ShaderGraphMaterial) throws {
      func vec(_ name: String, _ v: SIMD4<Float>) throws {
        try m.setParameter(name: name, value: .simd3Float(SIMD3(v.x, v.y, v.z)))
      }
      func scalar(_ name: String, _ v: Float) throws {
        try m.setParameter(name: name, value: .float(v))
      }
      if m.parameterNames.contains("Outline") {
        let ratio = p.outlineParams.z
        try vec("Outline", p.outlineColor * (.one + (p.lightColor - .one) * ratio))
        return
      }
      try vec("BaseFactor", p.baseColor)
      try vec("ShadeFactor", p.shadeColor)
      try vec("Light", p.lightColor)
      try vec("Ambient", p.ambientColor)
      try vec("Rim", p.rimColor)
      try vec("CapFactor", p.featureFlags.x > 0 ? p.matcapColor : .zero)
      try vec("Emission", p.emissiveFactor)
      try m.setParameter(name: "LightDirection", value: .simd3Float(p.lightDirection))
      try scalar("Power", max(p.rimParams.x, 0.00001))
      try scalar("Lift", p.rimParams.y)
      try scalar("RimMix", min(1, max(0, p.rimParams.z)))
      try scalar("Toony", min(1, max(0, p.shadeParams.y)))
      try scalar("Shift", p.shadeParams.x)
      try scalar("ShiftScale", p.featureFlags.z > 0 ? p.uvAnimation.w : 0)
      try scalar("Cosine", p.uvTransformRotation.x)
      try scalar("Sine", p.uvTransformRotation.y)
      try scalar("Spin", p.uvAnimation.z)
      try m.setParameter(name: "Scroll", value: .simd2Float([p.uvAnimation.x, p.uvAnimation.y]))
      try m.setParameter(name: "Scale", value: .simd2Float([p.uvTransform.x, p.uvTransform.y]))
      try m.setParameter(name: "Offset", value: .simd2Float([p.uvTransform.z, p.uvTransform.w]))
      if m.parameterNames.contains("Alpha") { try scalar("Alpha", p.baseColor.w) }
    }
  }
#endif

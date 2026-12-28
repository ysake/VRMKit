# Local shading evaluation

Track the experiment in #7. First capture the existing Metal path and an independent UniVRM reference (#17). Separate foreground shading from coverage and camera differences. Exercise a parameterized graph as an explicit alternative (#18). Keep defaults intact. Run on a local Mac. Require headset stereo and sustained resource checks (#6) before considering upstream changes. Do not commit models, captured images or local paths.

## Reproduce on macOS

Use a Metal-capable local Mac. The capture test is opt-in. Set VRMKIT_MODEL to the absolute path of an optional trusted local VRM. Keep licensed files and output outside version control.

```sh
mkdir -p .build/frames
VRMKIT_CAPTURE="$PWD/.build/frames" swift test --filter LocalShading
swift test --filter 'VRMRealityKitTests|GLTFAssetTests'
python3 scripts/compare-frames.py .build/frames/{metal,graph}-toon.png
```

The comparator needs NumPy and Pillow. Use sRGB images with dimensions divisible by 8. It reports absolute channel error (0–255), silhouette intersection over union and luminance SSIM on non-overlapping 8×8 blocks weighted by foreground. Black is the background. These measures cannot establish binocular comfort or frame time.

The reference is a sphere of radius 0.64, vertical FOV 34°, distance 3, 640×640, black background, no tone mapping or AA. Use UniVRM URP MToon10 with white directional light toward (−0.8, 0.5, −0.3) in Unity, black ambient, base sRGB (0.9, 0.55, 0.2), shade sRGB (0.35, 0.22, 0.15), shift 0, toony 0.9. The opposite camera Z convention reverses the light's Z in RealityKit. Mesh tessellation affects coverage. On the local Mac, Metal vs graph foreground MAE was 0.004. Unity vs Metal was 1.718 and Unity vs graph 1.716. These are observations for this fixture only.

## Integration

```swift
let shader = try await GraphMToonShader()
let loader = VRMEntityLoader(vrm: vrm, shaders: [shader])
let actor = try await loader.loadEntity()
actor.setMToonLighting(direction: [-0.8, 0.5, 0.3], color: .one, ambient: .zero)
```

Share a shader instance across loaders. Opt in explicitly. If template creation fails use the existing loader with its default shader list. No graph is selected automatically. Match the Metal linear ramp, light and ambient contribution, UV transform and animation, emission, rim, MatCap and alpha. Optional normal-map graphs fall back to geometric normals if unavailable. Non-mipmapped minification keeps base level only when the graph is first in the shader chain.

The inverted hull is for opaque materials. World width is bounded by the mesh budget. Use screenHeightInMeters only for a fixed subject plane. For a moving camera the default skips screen-relative outlines. Animated UVs on the width mask, exact sampler wrap/filter parity, per-device tone curves, required-extension support, transparent sorting/depth and stereo need further evaluation. Keep device comparison and profiling open. Shader graph vertex output terminology is described in the [material translation notes](https://github.com/studiomeije/usd-stage-blender/blob/main/docs/MATERIAL_TRANSLATION.md).

## Deferred roadmap

Planning only. First record real-device evidence in #6 and #18 and resolve blocking findings. Simulator results alone do not start this work.

1. **Independent evaluation project (#20).** Reproduce synthetic cases via a standalone CLI. Start with MToon and distinguish specification checks, comparisons between renderers and hardware measurements. Expand to loading, humanoid pose, expressions, springs and constraints. Keep engine adapters separate and report versions, tolerances, failures and skips.
2. **Optional automation (#21).** A separately maintained Codex Skill can prepare adapters, run the CLI, explain differences and repeat tests after approved changes. The CLI owns deterministic verdicts and must work independently.
3. **Independent visionOS MToon package ([#24](https://github.com/ysake/VRMKit/issues/24)).** After device review and blocker resolution, verify that an external client can register GraphMToonShader from VRMKitShaderGraph (working title) against an unmodified upstream release using public APIs alone. Test default fallback. Start with VRM 1.0 and document descriptor, UV, expression, lighting, sampler and VRM 0.x gaps. Compare synthetic cases against this prototype and UniVRM using #20. Record stereo, outlines, transparency, texture quality and device costs.
4. **Focused contributions (#22).** Maintain the renderer separately. Consider small public API proposals only for gaps demonstrated by the external client. Evaluate texture reuse, downsampling and bounded decoding independently. Require owner confirmation before upstream contact and include focused tests and synthetic evidence. Keep integration available during review.
5. **Future portability.** Evaluate broader rendering parity tooling after testing another migration. Match input, camera, coordinate system, lighting, color and time. Keep the reference engine out of the deployed application.

No new package, repository, Skill or upstream submission is part of this planning change.

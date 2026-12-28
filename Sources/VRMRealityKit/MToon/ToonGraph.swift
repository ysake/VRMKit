#if canImport(RealityKit)
  import Foundation

  /// Small, typed USDA emitter. No file contents or user-supplied strings enter the graph.
  enum ToonGraph {
    struct Port {
      let type: String
      let source: String
      var suffix: String {
        switch type {
        case "float3": return "vector3"
        case "float2": return "vector2"
        case "color3f": return "color3"
        case "color4f": return "color4"
        default: return type
        }
      }
    }

    static func source(transparent: Bool, normalMap: Bool = false, outline: Bool = false) -> Data {
      var declarations = ""
      var nodes = ""
      var serial = 0
      func value(_ type: String, _ raw: String) -> Port { Port(type: type, source: " = " + raw) }
      func f(_ x: Float) -> Port { value("float", String(x)) }
      func input(_ name: String, _ type: String = "float") -> Port {
        declarations += "    \(type) inputs:\(name)\n"
        return Port(type: type, source: ".connect = </Toon.inputs:\(name)>")
      }
      func node(_ id: String, _ type: String, _ args: [(String, Port)] = []) -> Port {
        serial += 1
        let name = "N\(serial)"
        let lines = args.map { "        \($1.type) inputs:\($0)\($1.source)" }.joined(
          separator: "\n")
        nodes += """
              def Shader "\(name)" {
                  uniform token info:id = "ND_\(id)"
          \(lines)
                  \(type) outputs:out
              }

          """
        return Port(type: type, source: ".connect = </Toon/\(name).outputs:out>")
      }
      func binary(_ op: String, _ a: Port, _ b: Port) -> Port {
        node(
          op + "_" + a.suffix + (a.type == b.type ? "" : "FA"), a.type, [("in1", a), ("in2", b)])
      }
      func add(_ a: Port, _ b: Port) -> Port { binary("add", a, b) }
      func sub(_ a: Port, _ b: Port) -> Port { binary("subtract", a, b) }
      func mul(_ a: Port, _ b: Port) -> Port { binary("multiply", a, b) }
      func unary(_ op: String, _ a: Port) -> Port { node(op + "_" + a.suffix, a.type, [("in", a)]) }
      func clip(_ x: Port) -> Port { unary("clamp", x) }
      func pair(_ x: Port, _ y: Port) -> Port {
        node("combine2_vector2", "float2", [("in1", x), ("in2", y)])
      }
      func channel(_ a: Port, _ i: Int) -> Port {
        node("extract_" + a.suffix, "float", [("in", a), ("index", value("int", String(i)))])
      }
      func color(_ v: Port) -> Port {
        node("convert_" + v.suffix + "_color3", "color3f", [("in", v)])
      }
      func rgb(_ name: String) -> Port { color(input(name, "float3")) }
      func mix(_ a: Port, _ b: Port, _ w: Port) -> Port {
        node("mix_color3", "color3f", [("bg", a), ("fg", b), ("mix", w)])
      }
      func dot(_ a: Port, _ b: Port) -> Port {
        node("dotproduct_vector3", "float", [("in1", a), ("in2", b)])
      }
      func image(_ name: String, _ uv: Port, _ fallback: String = "(1,1,1,1)") -> Port {
        node(
          "image_color4", "color4f",
          [
            ("file", input(name, "asset")), ("texcoord", uv),
            ("default", value("color4f", fallback)),
          ])
      }
      func rotate(_ uv: Port, _ c: Port, _ s: Port) -> Port {
        let x = channel(uv, 0)
        let y = channel(uv, 1)
        return pair(sub(mul(x, c), mul(y, s)), add(mul(x, s), mul(y, c)))
      }
      if outline {
        let world = value("string", "\"world\"")
        let n = node("normal_vector3", "float3", [("space", world)])
        let local = node(
          "transformvector_vector3", "float3",
          [
            ("in", n), ("fromspace", world),
            ("tospace", value("string", "\"object\"")),
          ])
        let mask = channel(image("WidthMap", node("texcoord_vector2", "float2")), 1)
        let amount = mul(input("Width"), mask)
        let span = unary("sqrt", dot(local, local))
        let limit = binary("divide", input("Budget"), binary("max", f(0.00001), span))
        let displacement = mul(local, binary("min", amount, limit))
        let vertex = node(
          "realitykit_geometrymodifier_2_0_vertexshader", "token",
          [("modelPositionOffset", displacement)])
        let surface = node("realitykit_unlit_surfaceshader", "token", [("color", rgb("Outline"))])
        return Data(
          """
          #usda 1.0
          def Material "Toon" {
          \(declarations)
              token outputs:mtlx:surface\(surface.source)
              token outputs:realitykit:vertex\(vertex.source)
          \(nodes)
          }
          """.utf8)
      }
      // RealityKit mesh UVs and MaterialX image sampling use the same convention.
      // Run VRM animation and KHR_texture_transform in glTF space.
      func flip(_ uv: Port) -> Port { pair(channel(uv, 0), sub(f(1), channel(uv, 1))) }
      let scale = input("Scale", "float2")
      let offset = input("Offset", "float2")
      let cosine = input("Cosine")
      let sine = input("Sine")
      func transformed(_ uv: Port) -> Port { add(rotate(mul(uv, scale), cosine, sine), offset) }
      let mesh = flip(node("texcoord_vector2", "float2"))
      let time = mul(
        node("time_float", "float"), channel(image("Mask", flip(transformed(mesh))), 2))
      let angle = mul(input("Spin"), time)
      let center = pair(f(0.5), f(0.5))
      let rotated = rotate(sub(mesh, center), unary("cos", angle), unary("sin", angle))
      let uv = flip(transformed(add(add(rotated, center), mul(input("Scroll", "float2"), time))))
      let base = image("Base", uv)
      let lit = mul(color(base), rgb("BaseFactor"))
      let shade = mul(color(image("Shade", uv)), rgb("ShadeFactor"))
      let world = value("string", "\"world\"")
      var n = node("normal_vector3", "float3", [("space", world)])
      if normalMap {
        let sample = node("convert_color3_vector3", "float3", [("in", color(image("Normal", uv)))])
        n = node(
          "normalmap", "float3", [("in", sample), ("normal", n), ("scale", input("NormalScale"))])
      }
      let view = node("realitykit_viewdirection_vector3", "float3", [("space", world)])
      let shift = add(input("Shift"), mul(channel(image("ShiftMap", uv), 0), input("ShiftScale")))
      let lighting = dot(n, input("LightDirection", "float3"))
      let halfWidth = sub(f(1), input("Toony"))
      let width = binary("max", mul(f(2), halfWidth), f(0.00001))
      let weight = clip(binary("divide", add(add(lighting, shift), halfWidth), width))
      let direct = rgb("Light")
      let ambient = rgb("Ambient")
      let diffuse = add(mul(mix(shade, lit, weight), direct), mul(lit, ambient))
      let rimBase = clip(add(sub(f(1), dot(n, view)), input("Lift")))
      let fresnel = binary("power", rimBase, input("Power"))
      let x = unary("normalize", binary("crossproduct", value("float3", "(0,1,0)"), view))
      let y = binary("crossproduct", view, x)
      let capUV = add(mul(pair(dot(n, x), dot(n, y)), f(0.495)), center)
      let cap = mul(color(image("Cap", capUV, "(0,0,0,1)")), rgb("CapFactor"))
      let rimLight = mix(value("color3f", "(1,1,1)"), add(direct, ambient), input("RimMix"))
      let rim = mul(mul(add(cap, mul(rgb("Rim"), fresnel)), color(image("RimMap", uv))), rimLight)
      let emission = mul(rgb("Emission"), color(image("Emit", uv)))
      var surface = [("color", add(add(diffuse, rim), emission))]
      if transparent {
        let alpha = mul(channel(base, 3), input("Alpha"))
        let cut = node(
          "ifgreatereq_float", "float",
          [("value1", alpha), ("value2", input("Cutoff")), ("in1", f(1)), ("in2", f(0))])
        surface.append(("opacity", add(alpha, mul(sub(cut, alpha), input("Cutout")))))
      }
      let out = node("realitykit_unlit_surfaceshader", "token", surface)
      return Data(
        """
        #usda 1.0
        def Material "Toon" {
        \(declarations)
            token outputs:mtlx:surface\(out.source)
        \(nodes)
        }
        """.utf8)
    }
  }
#endif

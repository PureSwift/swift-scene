@testable import SceneUSDKit
import Testing

/// Instancing on stages read from text, which Apple's USDKit on macOS 27.0.1 can't read (`instanceable` and
/// `variants` don't parse), against what OpenUSD 26.11 observes with `USD_ASSIGN_PROTOTYPES_DETERMINISTICALLY` set:
/// `Scenarios/InstanceScenarios.swift` covers the rest, against Apple's.
@Suite struct InstancingTests {
    /// Instances selecting different variants have different prototypes, numbered by their first instances' paths;
    /// an instance in a prototype shares the prototype of the stage's instances like it.
    @Test func variantsMakePrototypes() throws {
        let stage = try USDStage(string: """
        #usda 1.0
        def Xform "Leaf"
        {
            def Cube "Geo"
            {
            }
        }

        def Xform "Asset" (
            variantSets = "look"
            variants = {
                string look = "red"
            }
        )
        {
            def Xform "Inner" (
                instanceable = true
                references = </Leaf>
            )
            {
            }
            variantSet "look" = {
                "blue" {
                    def Scope "Blue"
                    {
                    }

                }
                "red" {
                    def Scope "Red"
                    {
                    }

                }
            }
        }

        def Scope "Group"
        {
            def Xform "B" (
                instanceable = true
                references = </Asset>
                variants = {
                    string look = "blue"
                }
            )
            {
            }

            def Xform "A" (
                instanceable = true
                references = </Asset>
            )
            {
            }
        }
        """)
        func prototype(_ path: USDLayer.Path) -> String { stage.prim(at: path).prototype.path.description }
        #expect(prototype("/Asset/Inner") == "/__Prototype_1")
        #expect(prototype("/Group/A") == "/__Prototype_2")
        #expect(prototype("/Group/B") == "/__Prototype_3")
        #expect(stage.prim(at: "/__Prototype_2").children.map(\.path.description) == ["/__Prototype_2/Red", "/__Prototype_2/Inner"])
        #expect(stage.prim(at: "/__Prototype_3").children.map(\.path.description) == ["/__Prototype_3/Blue", "/__Prototype_3/Inner"])
        #expect(prototype("/__Prototype_3/Inner") == "/__Prototype_1")
        #expect(prototype("/Group/A/Inner") == "/__Prototype_1")
        #expect(stage.prim(at: "/Group/A/Inner").children.map(\.path.description) == ["/Group/A/Inner/Geo"])
        #expect(!stage.prim(at: "/__Prototype_1/Inner").isValid && !stage.prim(at: "/__Prototype_4").isValid)
    }

    /// Only the sites an instance's own arcs bring in make its prototype: its own opinions on its descendants, and
    /// those its ancestors bring in, don't reach them.
    @Test func ancestorsOpinionsDontReachPrototypes() throws {
        let stage = try USDStage(string: """
        #usda 1.0
        def Xform "Leaf"
        {
            def Cube "Geo"
            {
                double weight = 3
            }
        }

        def Xform "Y"
        {
            def Xform "I" (
                instanceable = true
                references = </Leaf>
            )
            {
                over "Geo"
                {
                    double weight = 9
                }
            }
        }

        def Xform "X" (
            references = </Y>
        )
        {
        }

        def Xform "W" (
            references = </Y>
        )
        {
            over "I"
            {
                over "Geo"
                {
                    double weight = 7
                }
            }
        }
        """)
        for path: USDLayer.Path in ["/Y/I", "/X/I", "/W/I"] {
            #expect(stage.prim(at: path).prototype.path.description == "/__Prototype_1", "\(path)")
            #expect((stage.prim(at: path.appendingChild("Geo")).attribute(named: "weight").value() as Double?) == 3, "\(path)")
        }
        #expect((stage.prim(at: "/__Prototype_1/Geo").attribute(named: "weight").value() as Double?) == 3)
    }

    /// A prototype's root is an untyped `def` at the stage's root, without properties or metadata, a model and group
    /// as the pseudo-root is; the stage's traversals don't reach it.
    @Test func prototypeRootIsBare() throws {
        let stage = try USDStage(string: """
        #usda 1.0
        def Mesh "Leaf" (
            kind = "component"
        )
        {
            double w = 1
            def Cube "A"
            {
            }
        }

        def Xform "P" (
            instanceable = true
            references = </Leaf>
        )
        {
            double own = 2
        }
        """)
        let instance = stage.prim(at: "/P")
        #expect(instance.isInstance && instance.children(where: .all).isEmpty)
        #expect(instance.authoredPropertyNames.map(\.string) == ["own", "w"])
        let prototype = instance.prototype
        #expect(prototype.path == "/__Prototype_1" && prototype.isPrototype && !instance.isPrototype)
        #expect(prototype.typeName == "" && prototype.specifier == .def && prototype.propertyNames.isEmpty)
        #expect(prototype.isModel && prototype.isGroup && !prototype.isComponent && prototype.isActive && prototype.isDefined)
        #expect(prototype.parent?.path == .absoluteRoot)
        #expect(prototype.children.map(\.path.description) == ["/__Prototype_1/A"])
        #expect(!stage.allDescendants.contains { $0.path.description.hasPrefix("/__Prototype") })
        #expect(stage.prim(at: "/P/A").isValid && stage.prim(at: "/P/A").parent?.path == "/P")
    }
}

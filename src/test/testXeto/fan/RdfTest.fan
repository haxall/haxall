//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   10 Aug 2026  Creation
//

using util
using xeto
using xetoc
using xetom
using haystack

**
** RdfTest
**
class RdfTest : AbstractXetoTest
{
  Void testTemporaryLibraryCannotRebindShaclPrefix()
  {
    ns := createNamespace(["sys"])
    lib := XetoCompiler.init
    {
      it.ns = ns
      it.libName = "sh"
      it.tempLib = true
      it.input = Str<|pragma: Lib <version:"1.0.0", depends:{{lib:"sys"}}>
                      Thing: Dict {}|>.toBuf.toFile(`sh.xeto`)
    }.compileLib
    buf := Buf()
    exporter := RdfExporter(ns, buf.out, Etc.dict0).start
    verifyErr(UnsupportedErr#) { exporter.lib(lib) }
    verifyEq(buf.size, 0)
  }

  Void testRdfQueryCompiler()
  {
    ns := XetoEnv.cur.resolveNamespace(["sys"])
    lib := ns.compileTempLib(
      Str<|Target: Dict { hit }
           Child: Target { extra }
           Holder: Dict {
             next: Ref?
             direct: Query<of:Target, via:"next">
             deep: Query<of:Target, via:"next+">
             identity: Query<of:Target, via:"id">
             identityDeep: Query<of:Target, via:"id+">
             specRef: Query<of:Target, via:"spec">
             specDeep: Query<of:Target, via:"spec+">
             inverse: Query<of:Target, inverse:"Holder.direct">
             inverseDeep: Query<of:Target, inverse:"Holder.deep">
             star: Query<of:Target, via:"next*">
           }
           Inherited: Holder {}
           Loose: Dict {}|>)
    compiler := RdfQueryCompiler(ns, lib)
    direct := compiler.compile("Holder.direct", "urn:source")
    deep := compiler.compile("Holder.deep", "urn:source")
    verifyEq(direct.plan.traversal.repetition, RdfQueryRepetition.oneHop)
    verifyEq(direct.plan.traversal.direction, RdfQueryDirection.forward)
    ["Holder.identity", "Holder.identityDeep"].each |slot|
    {
      identity := compiler.compile(slot, "urn:source")
      verifyEq(identity.plan.traversal.step, RdfQueryStep.identity)
      verifyNull(identity.plan.traversal.propertyIri)
      verify(identity.boundSparql.contains("BIND(?subject AS ?result)"))
      verify(identity.inputShapes.contains("sh:targetNode <urn:source>"))
      verifyFalse(identity.inputShapes.contains("hasRefField"))
    }
    ["Holder.specRef", "Holder.specDeep"].each |slot|
    {
      specRef := compiler.compile(slot, "urn:source")
      verifyEq(specRef.plan.traversal.step, RdfQueryStep.specReference)
      verify(specRef.plan.traversal.propertyIri.endsWith("#spec"))
      verifyFalse(specRef.inputShapes.contains("#hasRefField>"))
    }
    // Native execution does not resolve unqualified inverse Query names.
    verifyErr(UnsupportedErr#) { compiler.resolve("Holder.inverse") }
    verifyErr(UnsupportedErr#) { compiler.resolve("Holder.inverseDeep") }
    verifyEq(deep.plan.traversal.repetition, RdfQueryRepetition.oneOrMore)
    verifyEq(direct.plan.traversal.propertyIri, deep.plan.traversal.propertyIri)
    verifyEq(direct.plan.traversal.propertyIri, "http://xeto.dev/rdf/tag#next")
    verifyEq(direct.plan.resultClassIris.size, 2)
    verify(direct.boundSparql.contains("VALUES ?subject { <urn:source> }"))
    verifyFalse(direct.sparql.contains("VALUES ?subject"))
    verify(deep.inputShapes.contains("sh:zeroOrMorePath"))
    verifyFalse(direct.inputShapes.contains("#hasRefField>"))
    verify(direct.resultShapes.resultShapeIri.endsWith("#Target/constraints"))
    verifyErr(ReadonlyErr#) { direct.plan.resultClassIris.clear }
    verifyErr(ArgErr#) { compiler.compile("Holder.direct", "urn:a> ?x ?y") }
    verifyErr(UnsupportedErr#) { compiler.resolve("Holder.star") }
  }

  Void testInheritedQueryOverridesAndGlobalFieldProperties()
  {
    ns := createNamespace(["sys"])
    lib := ns.compileTempLib(
      Str<|Target: Dict {}
           Narrow: Target {}
           Owner: Dict {
             *next: Ref
             alternate: Ref?
             selected: Query<of:Target, via:"next">
           }
           Inherited: Owner {}
           Override: Owner {
             selected: Query<of:Narrow, via:"alternate+">
           }|>)
    compiler := RdfQueryCompiler(ns, lib)
    inherited := compiler.resolve("Inherited.selected")
    qualified := compiler.resolve("${lib.name}::Inherited.selected")
    verifyEq(inherited.querySlot, qualified.querySlot)
    verifyEq(inherited.resultType, lib.spec("Target"))
    verifyEq(inherited.traversal.repetition, RdfQueryRepetition.oneHop)
    verifyEq(inherited.traversal.propertyIri, "http://xeto.dev/rdf/tag#next")
    overridden := compiler.resolve("Override.selected")
    verifyEq(overridden.resultType, lib.spec("Narrow"))
    verifyEq(overridden.traversal.tag, "alternate")
    verifyEq(overridden.traversal.repetition, RdfQueryRepetition.oneOrMore)
    verifyEq(overridden.traversal.propertyIri, "http://xeto.dev/rdf/tag#alternate")
  }

  Void testQueryMemberAncestryAndComputedSugarReferences()
  {
    ns := createNamespace(["sys"])
    lib := ns.compileTempLib(
      Str<|Target: Dict { *hot: Marker, *cold: Marker, *label: Str }
           Hot: Target <sugar> { hot, label: Str "default" }
           Owner: Dict { results: Query<of:Target, via:"next"> { wanted: Target { hot } } }
           Inherited: Owner {}
           Child: Owner { results: { wanted: { cold } } }
           NominalLink: Dict { target: Ref<of:Target>, targets: MultiRef<of:Target> }
           SugarLink: Dict { target: Ref<of:Hot> }|>)
    ["NominalLink", "SugarLink"].each |name|
    {
      buf := Buf()
      RdfExporter(ns, buf.out, Etc.dict1("schemaOnly", Marker.val)).start.spec(lib.spec(name)).end
      rdf := buf.flip.readAllStr.replace(lib.name, "temp")
      verify(rdf.contains("temp:Owner.results.wanted a rdfs:Class ; rdfs:subClassOf temp:Target"), rdf)
      verify(rdf.contains("temp:Child.results.wanted a rdfs:Class ; rdfs:subClassOf temp:Owner.results.wanted"), rdf)
      verifyFalse(rdf.contains("temp:Inherited.results.wanted a rdfs:Class"), rdf)
      verifyFalse(rdf.contains("rdfs:subClassOf temp:Hot"), rdf)
      verifyEq(propertyShape(rdf, name + ".target").contains("sh:or"), name == "SugarLink", rdf)
      reusable := RdfQueryResultShaclShapes.compile(ns, lib.spec(name)).turtleShapes
      memberClass := "sh:class <http://xeto.dev/rdf/${lib.name}-${lib.version}#Owner.results.wanted>"
      verifyEq(reusable.contains(memberClass), name == "SugarLink", reusable)
    }
  }

  Void testSugarReferenceFittingDoesNotValidateTargetFields()
  {
    ns := createNamespace(["sys"])
    lib := ns.compileTempLib(
      Str<|Target: Dict { *hot: Marker, *label: Str }
           Hot: Target <sugar> { hot, label: Str "default" }
           Link: Dict { value: Ref<of:Hot>, values: MultiRef<of:Hot> }
           Nested: Dict { value: Hot }|>)
    link := RdfQueryResultShaclShapes.compile(ns, lib.spec("Link")).turtleShapes
    // Every structural candidate inherits the global hot Marker.
    verify(link.contains("#Target>"), link)
    verify(link.contains("sh:path <http://xeto.dev/rdf#hasMarker> ; sh:hasValue <http://xeto.dev/rdf/tag#hot>"), link)
    verifyFalse(link.contains("#hasRefField>"), link)
    verify(link.contains("sh:path <http://xeto.dev/rdf/tag#values>"), link)
    verifyEq(countMatches(link, "sh:minCount 1 ;"), 2, link)
    // The defaulted label is a validation requirement, not a fitting predicate.
    verifyFalse(link.contains("tag#label>"), link)
    verifyFalse(link.contains("sh:node <"), link)
    nested := RdfQueryResultShaclShapes.compile(ns, lib.spec("Nested")).turtleShapes
    verify(nested.contains("sh:node <"), nested)
    verify(nested.contains("sh:path <http://xeto.dev/rdf/tag#label>"), nested)
  }

  Void testSugarQuerySeparatesNominalMembershipFromStructuralFallback()
  {
    ns := createNamespace(["sys"])
    lib := ns.compileTempLib(
      Str<|Base: Dict { required, *hot: Marker, *label: Str }
           Sweet: Base <sugar> { hot, label: "default" }
           Equivalent: Base <sugar> { hot }
           Either: Sweet | Base
           Queries: Dict {
             sweet: Query<of:Sweet, via:"id">
             either: Query<of:Either, via:"id">
           }|>)
    compiler := RdfQueryCompiler(ns, lib)
    sweet := compiler.compile("Queries.sweet", "urn:source")
    verify(sweet.plan.resultClassIris.any |p| { p.endsWith("#Equivalent") })
    verify(sweet.plan.sugar.anchorClassIris.any |p| { p.endsWith("#Base") })
    verifyEq(sweet.plan.sugar.constraints.size, 1)
    // Either fits the anchor but does not inherit its operands' hot declaration.
    verifyEq(sweet.plan.sugar.constraints.first.kind, RdfSugarValueKind.presence)
    verify(sweet.resultShapes.turtleShapes.contains("sh:hasValue <http://xeto.dev/rdf/tag#hot>"))
    verifyFalse(sweet.resultShapes.turtleShapes.contains("sh:target"))
    // A union uses nominal/computed subtyping, not sugar's record fallback.
    either := compiler.compile("Queries.either", "urn:source")
    verifyEq(either.plan.sugar, null)
  }

  Void testStoredSpecReference()
  {
    rdf := exportWithOpts(
      Str<|Base: Dict {}
           Child: Base {}
           @reading: Child {}|>, Etc.dict1("instancesOnly", Marker.val))
    reading := instanceBlock(rdf, "reading")
    verify(reading.contains("sys:spec temp:Child"), reading)
    verifyFalse(reading.contains("sys:hasRefField sys:spec"), reading)
    verifyFalse(reading.contains("sys:spec temp:Base"), reading)
  }

  Void testDeclaredAndInheritedSpecConstraintsUseSharedProperty()
  {
    ns := createNamespace(["sys"])
    lib := ns.compileTempLib(
      Str<|Record: Dict { spec: Ref }
           Child: Record {}|>)
    buf := Buf()
    RdfExporter(ns, buf.out, Etc.dict1("schemaOnly", Marker.val)).start.lib(lib).end
    schemaRdf := buf.flip.readAllStr.replace(lib.name, "temp")
    ["Record", "Child"].each |name|
    {
      classShape := resourceBlock(schemaRdf, "temp:$name")
      resultShapes := RdfQueryResultShaclShapes.compile(ns, lib.spec(name))
        .turtleShapes.replace(lib.name, "temp")
      [classShape, resultShapes].each |shape|
      {
        verify(shape.contains("sh:path sys:spec"), shape)
        verify(shape.contains("sh:nodeKind sh:IRI"), shape)
        verify(shape.contains("sh:class rdfs:Class"), shape)
        verify(shape.contains("sh:minCount 1"), shape)
        verify(shape.contains("sh:maxCount 1"), shape)
        verifyFalse(shape.contains("sh:path temp:Record.spec"), shape)
        verifyFalse(shape.contains("sh:path temp:Child.spec"), shape)
      }
      verifyFalse(resultShapes.contains("sh:target"), resultShapes)
    }
  }

  Void testLookupRecordIdCannotNameSpec()
  {
    ns := createNamespace(["sys"])
    buf := Buf()
    id := Ref("sys::Dict")
    record := Etc.dict1("id", id)
    verifyErrMsg(ArgErr#, "lookup record ID @sys::Dict is also the ID of a spec")
    {
      RdfExporter(ns, buf.out, Etc.dict0).start.instance(record)
    }
    verifyEq(buf.size, 0)

    // A temporary library can be exported before it is installed in ns.
    lib := ns.compileTempLib("Pump: Dict { speed: Int }")
    slotId := Ref("${lib.name}::Pump.speed")
    verifyErrMsg(ArgErr#, "lookup record ID @${slotId.id} is also the ID of a spec")
    {
      RdfExporter(ns, buf.out, Etc.dict0).start.runtimeInstances(lib, [Etc.dict1("id", slotId)])
    }
  }

  Void testTemporaryMixinGlobalChoice()
  {
    ns := createNamespace(["sys"])
    lib := ns.compileTempLib(
      Str<|Mode: Choice
           AutoMode: Mode { autoMode }
           +Entity { *mode: Mode }|>)
    tags := Str:Obj["id":Ref("sample"), "spec":Ref("sys::Entity"), "autoMode":Marker.val]
    buf := Buf()
    opts := Etc.dict1("baseUri", `urn:project:`)
    RdfExporter(ns, buf.out, opts).start.runtimeInstances(lib, [Etc.makeDict(tags)]).end
    rdf := buf.flip.readAllStr
    verify(rdf.contains("<http://xeto.dev/rdf/tag#mode> ${lib.name}:AutoMode"), rdf)
    tags["mode"] = Ref("target")
    verifyErrMsg(ArgErr#, "record @sample stores a value under Choice slot ${lib.name}::Entity.mode")
    {
      RdfExporter(ns, Buf().out, opts).start.runtimeInstances(lib, [Etc.makeDict(tags)])
    }
  }

  Void testRuntimeExportUsesOnlySuppliedRecords()
  {
    ns := createNamespace(["sys"])
    lib := ns.compileTempLib(
      Str<|Record: Dict {}
           @libraryRecord: Record {}|>)
    untyped := Etc.makeDict(["id":Ref("${lib.name}::untyped")])
    typed := Etc.makeDict(["id":Ref("${lib.name}::typed"), "spec":Ref("${lib.name}::Record")])
    buf := Buf()
    RdfExporter(ns, buf.out, Etc.dict0).start.runtimeInstances(lib, [untyped, typed]).end
    rdf := buf.flip.readAllStr.replace(lib.name, "temp")
    untypedRdf := instanceBlock(rdf, "untyped")
    verify(untypedRdf.contains("sys:Entity"), untypedRdf)
    verifyFalse(untypedRdf.contains("sys:spec"), untypedRdf)
    verifyFalse(untypedRdf.contains("sys:hasRefField"), untypedRdf)
    typedRdf := instanceBlock(rdf, "typed")
    verify(typedRdf.contains("sys:spec temp:Record"), typedRdf)
    verifyFalse(typedRdf.contains("sys:hasRefField sys:spec"), typedRdf)
    verifyFalse(rdf.contains("temp:libraryRecord"), rdf)
  }

  Void testSugarMatchingUsesActiveDownstreamClasses()
  {
    base := Str<|pragma: Lib <version:"1.0.0", depends:{{lib:"sys"}}>
                 Base: Dict { *hot: Marker }
                 Hot: Base <sugar> { hot }
                 Left: Base {}
                 Right: Base {}
                 Local: Left | Right
                 Probe: Dict {
                   pick: Query<of:Hot, via:"id">
                   checks: Query<of:Base, via:"id"> { wanted: Base { hot } }
                 }|>
    outside := Str<|pragma: Lib <version:"1.0.0", depends:{{lib:"sys"},{lib:"scope.base"}}>
                    Open: Left | Right
                    DownProbe: Probe { checks: { wanted: Base { hot } } }
                    Mode: Choice
                    AutoMode: Mode { autoMode }|>
    overlay := Str<|pragma: Lib <version:"1.0.0", depends:{{lib:"sys"},{lib:"scope.outside"}}>
                    +Open { *hot: Mode }|>
    stage := tempDir + `scope/`
    ["scope.base":base, "scope.outside":outside, "scope.first":overlay, "scope.second":overlay]
      .each |src, name| { (stage + `src/xeto/${name}/lib.xeto`).create.out.printLine(src).close }
    env := FileEnv("scope", [stage].addAll(XetoEnv.cur.path))
    ns := env.resolveNamespace(["scope.outside"])
    compiler := RdfQueryCompiler(ns, ns.lib("scope.base"))
    select := compiler.compile("Probe.pick", "urn:start").boundSparql
    verify(select.contains("scope.outside:Open"), select)
    body := compiler.compileBodyValidation("Probe.checks", "urn:start").constructSparql
    verify(body.contains("scope.outside:Open"), body)
    claim := body.index("?claim sys:spec ?declaredSpec . VALUES ?declaredSpec {")
    verifyNotNull(claim, body)
    verify(body[claim..<body.index("}", claim)].contains("scope.outside:DownProbe.checks.wanted"), body)

    ns = env.resolveNamespace(["scope.first", "scope.second"])
    compiler = RdfQueryCompiler(ns, ns.lib("scope.base"))
    ambiguous := "Ambiguous mixin property for scope.outside::Open.hot: scope.first::Open.hot, scope.second::Open.hot"
    verifyErrMsg(UnsupportedErr#, ambiguous)
    {
      compiler.compile("Probe.pick", "urn:start")
    }
    verifyErrMsg(UnsupportedErr#, ambiguous)
    {
      compiler.compileBodyValidation("Probe.checks", "urn:start")
    }
  }

  Void testQualifiedInverseIdentityAndSpecQueryCompilation()
  {
    ns := createNamespace(["sys"])
    src := Str<|pragma: Lib <version:"0.0.0", depends:{{lib:"sys"}}>
                Target: Dict {}
                Holder: Dict {
                  identity: Query<of:Target, via:"id">
                  identityDeep: Query<of:Target, via:"id+">
                  specRef: Query<of:Target, via:"spec">
                  specDeep: Query<of:Target, via:"spec+">
                  identityInverse: Query<of:Target, inverse:"test.rdf.inverse::Holder.identity">
                  identityDeepInverse: Query<of:Target, inverse:"test.rdf.inverse::Holder.identityDeep">
                  specInverse: Query<of:Target, inverse:"test.rdf.inverse::Holder.specRef">
                  specDeepInverse: Query<of:Target, inverse:"test.rdf.inverse::Holder.specDeep">
                }|>
    // A fixed library name lets the fixture use fully qualified inverse names.
    lib := XetoCompiler.init
    {
      it.ns = ns
      it.libName = "test.rdf.inverse"
      it.tempLib = true
      it.input = src.toBuf.toFile(`inverse.xeto`)
    }.compileLib
    compiler := RdfQueryCompiler(ns, lib)
    ["identityInverse":RdfQueryRepetition.oneHop,
     "identityDeepInverse":RdfQueryRepetition.oneOrMore].each |repetition, name|
    {
      artifacts := compiler.compile("Holder.$name", "urn:source")
      traversal := artifacts.plan.traversal
      verifyEq(traversal.direction, RdfQueryDirection.inverse)
      verifyEq(traversal.repetition, repetition)
      verify(artifacts.inputShapes.contains("sh:targetNode <urn:source>"))
      verifyEq(traversal.step, RdfQueryStep.identity)
      verifyNull(traversal.propertyIri)
      verify(artifacts.boundSparql.contains("BIND(?subject AS ?result)"))
      verifyFalse(artifacts.inputShapes.contains("hasRefField"))
    }
    sysVersion := ns.lib("sys").version
    specIri := "http://xeto.dev/rdf/sys-${sysVersion}#spec"
    ["specInverse":RdfQueryRepetition.oneHop,
     "specDeepInverse":RdfQueryRepetition.oneOrMore].each |repetition, name|
    {
      artifacts := compiler.compile("Holder.$name", "urn:source")
      traversal := artifacts.plan.traversal
      verifyEq(traversal.direction, RdfQueryDirection.inverse)
      verifyEq(traversal.repetition, repetition)
      verifyEq(traversal.step, RdfQueryStep.specReference)
      verifyEq(traversal.propertyIri, specIri)
      verify(artifacts.boundSparql.contains("PREFIX sys: <http://xeto.dev/rdf/sys-${sysVersion}#>"))
      verify(artifacts.inputShapes.contains("sh:targetNode <urn:source>"))
      switch (repetition)
      {
        case RdfQueryRepetition.oneHop:
          verify(artifacts.boundSparql.contains("?subject ^sys:spec ?result"))
          verifyFalse(artifacts.boundSparql.contains("?referenceProperty ?subject"))
          verifyFalse(artifacts.inputShapes.contains("sh:targetClass"))
          verifyFalse(artifacts.inputShapes.contains("hasRefField"))
        case RdfQueryRepetition.oneOrMore:
          verify(artifacts.boundSparql.contains("?subject ^sys:spec+ ?result"))
          verifyFalse(artifacts.boundSparql.contains("?referenceProperty ?subject"))
          verify(artifacts.inputShapes.contains("sh:targetClass"))
          verifyFalse(artifacts.inputShapes.contains("hasRefField"))
        default: fail("Unhandled repetition: $repetition")
      }
    }
  }

  Void testQueryBodyArtifactsKeepRequirementCountsSeparateFromSelection()
  {
    ns := createNamespace(["sys"])
    lib := ns.compileTempLib(
      Str<|Target: Dict { hit }
           Holder: Dict {
             next: MultiRef?
             results: Query<of:Target, via:"next"> {
               required: Target
               optional: Target?
             }
           }|>)
    compiler := RdfQueryCompiler(ns, lib)
    artifacts := compiler.compileBodyValidation("Holder.results", "urn:source")
    verifyEq(artifacts.querySlot, "${lib.name}::Holder.results")
    verifyEq(artifacts.requirementNameByIri.vals.sort, ["optional", "required"])
    verify(artifacts.constructSparql.contains("\nCONSTRUCT { <urn:source> ?requirement ?result }"))
    verify(artifacts.constructSparql.contains("?claim"))
    verify(artifacts.inputShapes.contains("sh:targetNode <urn:source>"))
    verify(artifacts.bodyShapes.contains("sh:minCount 0 ; sh:maxCount 1"))
    verify(artifacts.bodyShapes.contains("sh:minCount 1 ; sh:maxCount 1"))
    verifyFalse(artifacts.bodyShapes.contains("Target.hit"))
    verifyErr(UnsupportedErr#) { compiler.compile("Holder.results", "urn:source") }
  }

  Void testRdfQueryResultShaclShapes()
  {
    ns := XetoEnv.cur.resolveNamespace(["sys"])
    lib := ns.compileTempLib(
      Str<|Bare: Dict {}
           Detail: Dict { ready, quantity: UnitQuantity? }
           Result: Dict { detail: Detail, empty: Bare, quantity: UnitQuantity? }
           Recursive: Dict { child: Recursive? }|>)
    shapes := RdfQueryResultShaclShapes.compile(ns, lib.spec("Result"))
    rdf := shapes.turtleShapes
    verify(shapes.resultShapeIri.endsWith("#Result/constraints"))
    verify(rdf.contains("#Detail/constraints>"), rdf)
    verify(rdf.contains("#Bare/constraints> a sh:NodeShape"), rdf)
    verify(rdf.contains("sh:hasValue <http://xeto.dev/rdf/tag#ready>"), rdf)
    verifyFalse(rdf.contains("sh:target"), rdf)
    verifyFalse(rdf.contains("owl:imports"), rdf)
    verifyFalse(rdf.contains("a rdfs:Class"), rdf)
    verifyEq(countMatches(rdf, "#UnitQuantityShape/constraints> a sh:NodeShape"), 1)
    recursive := RdfQueryResultShaclShapes.compile(ns, lib.spec("Recursive"))
    verifyEq(countMatches(recursive.turtleShapes, "#Recursive/constraints> a sh:NodeShape"), 1)
    verifyErr(UnsupportedErr#) { RdfQueryResultShaclShapes.compile(ns, ns.spec("sys::Str")) }
  }

  Void testEffectiveInheritanceAndMarkers()
  {
    rdf := export(
      Str<|Person : Dict <doc:"A person"> {
               dis: Str <doc:"Display name">
               active
               temporary: Marker?
             }

             Employee : Person|>)

    // Employee receives effective validation constraints, but vocabulary
    // resources and documentation remain owned by their declarations.
    verify(rdf.contains("temp:Employee\n  a sys:Class ;\n  a rdfs:Class ;\n  a sh:NodeShape ;"))
    verify(rdf.contains("sh:targetClass temp:Employee ;"))
    verify(rdf.contains("sh:path <http://xeto.dev/rdf/tag#dis> ;"))
    verifyEq(countMatches(rdf, "xetoRdf:hasMarker temp:Person.active ;"), 2)
    verifyEq(countMatches(rdf, "xetoRdf:hasMarker temp:Person.temporary ;"), 2)
    verifyEq(countMatches(rdf, "sh:hasValue <http://xeto.dev/rdf/tag#active> ;"), 2)
    verifyEq(countMatches(rdf, "sh:hasValue <http://xeto.dev/rdf/tag#temporary> ;"), 0)
    verifyEq(countMatches(rdf, "rdfs:comment \"A person\"@en ;"), 1)
    verifyEq(countMatches(rdf, "temp:Person.dis\n  a rdf:Property ;"), 1)
  }

  Void testAbstractSpecValidatesFieldsWithoutRejectingDirectType()
  {
    rdf := export(
      Str<|AbstractThing : Dict <abstract> {
               dis: Str
             }

             ConcreteThing : AbstractThing|>)

    abstractRdf := rdf[rdf.index("temp:AbstractThing\n")..<rdf.index("temp:ConcreteThing\n")]
    verify(abstractRdf.contains("a sh:NodeShape ;"), abstractRdf)
    verify(abstractRdf.contains("sh:path <http://xeto.dev/rdf/tag#dis>"), abstractRdf)
    verify(abstractRdf.contains("sh:minCount 1"), abstractRdf)
    verifyFalse(abstractRdf.contains("sh:hasValue temp:AbstractThing"), abstractRdf)

    concrete := rdf[rdf.index("temp:ConcreteThing\n")..-1]
    verifyFalse(concrete.contains("sh:hasValue temp:ConcreteThing"), concrete)
  }

  Void testScalarConstraints()
  {
    rdf := export(
      Str<|Code : Scalar <pattern:"[A-Z]{2}">

             Reading : Dict {
               label: Str <nonEmpty, minSize:2, maxSize:40>
               count: Int <minVal:1, maxVal:60>
               value: Number
               enabled: Bool
               commissioned: Date
               code: Code
               fixed: Str <invariant> "ok"
               optional: Str?
             }|>)

    verify(rdf.contains("sh:path <http://xeto.dev/rdf/tag#label> ;\n    sh:datatype xsd:string ;"))
    verify(rdf.contains("sh:minLength 2 ;"))
    verify(rdf.contains("sh:maxLength 40 ;"))
    verify(rdf.contains("sh:pattern \"\\\\S\" ;"))

    verify(rdf.contains("sh:path <http://xeto.dev/rdf/tag#count> ;\n    sh:datatype xsd:integer ;"))
    verify(rdf.contains("sh:minInclusive 1 ;"))
    verify(rdf.contains("sh:maxInclusive 60 ;"))
    value := rdf[rdf.index("sh:path <http://xeto.dev/rdf/tag#value> ;")..-1].splitLines
    verify(value.any |line| { line.contains("sh:or ( [ sh:datatype xsd:double ;") })
    verify(value.any |line| { line.contains("sh:class qudt:QuantityValue ;") })
    verify(rdf.contains("sh:path <http://xeto.dev/rdf/tag#enabled> ;\n    sh:datatype xsd:boolean ;"))
    verify(rdf.contains("sh:path <http://xeto.dev/rdf/tag#commissioned> ;\n    sh:datatype xsd:date ;"))
    verify(rdf.contains("sh:path <http://xeto.dev/rdf/tag#code> ;\n    sh:datatype temp:Code ;"))
    verify(rdf.contains("sh:pattern \"[A-Z]{2}\" ;"))
    verify(rdf.contains("sh:hasValue \"ok\"^^xsd:string ;"))

    // A custom scalar without direct validation constraints is vocabulary,
    // not an empty SHACL shape.
    code := rdf[rdf.index("temp:Code\n")..<rdf.index("temp:Reading\n")]
    verify(code.contains("a rdfs:Datatype ;"), code)
    verifyFalse(code.contains("a sh:NodeShape"))
  }

  Void testExtendedScalarConstraints()
  {
    rdf := export(
      Str<|Reading : Dict {
               value: Number <minVal:1.5, maxVal:2.5>
               observedAt: Time
               timestamp: DateTime
               source: Uri
               zone: TimeZone
               patterned: Str <pattern:"\\d{2}">
               optional: Str?
               fixedCount: Int <invariant> 7
               fixedEnabled: Bool <invariant> "true"
               fixedDate: Date <invariant> "2026-08-10"
               defaulted: Str "fallback"
             }|>)

    value := propertyShape(rdf, "Reading.value")
    verify(value.contains("sh:datatype xsd:double ;"))
    verify(value.contains("sh:minInclusive \"1.5\"^^xsd:double ;"))
    verify(value.contains("sh:maxInclusive \"2.5\"^^xsd:double ;"))

    verify(propertyShape(rdf, "Reading.observedAt").contains("sh:datatype xsd:time ;"))
    verify(propertyShape(rdf, "Reading.timestamp").contains("sh:datatype xsd:dateTime ;"))
    verify(propertyShape(rdf, "Reading.source").contains("sh:datatype xsd:anyURI ;"))
    zone := propertyShape(rdf, "Reading.zone")
    verify(zone.contains("sh:datatype xsd:string ;"), zone)

    patterned := propertyShape(rdf, "Reading.patterned")
    verify(patterned.contains("sh:pattern \"\\\\d{2}\" ;"))

    optional := propertyShape(rdf, "Reading.optional")
    verifyFalse(optional.contains("sh:minCount"))
    verify(optional.contains("sh:maxCount 1 ;"))

    verify(propertyShape(rdf, "Reading.fixedCount")
      .contains("sh:hasValue \"7\"^^xsd:integer ;"))
    verify(propertyShape(rdf, "Reading.fixedEnabled")
      .contains("sh:hasValue \"true\"^^xsd:boolean ;"))
    verify(propertyShape(rdf, "Reading.fixedDate")
      .contains("sh:hasValue \"2026-08-10\"^^xsd:date ;"))
    verifyFalse(propertyShape(rdf, "Reading.defaulted").contains("sh:hasValue"))

    // Built-in scalar patterns describe Xeto source syntax, not RDF values.
    verifyEq(countMatches(rdf, "sh:pattern "), 1)
  }

  Void testDeterministicOutput()
  {
    src := Str<|Reading : Dict {
                 label: Str <nonEmpty, minSize:2>
                 count: Int <minVal:1>
                }|>
    verifyEq(export(src), export(src))
  }

  Void testCompleteSupportedProfileClosure()
  {
    src := Str<|Code : Scalar <pattern:"[A-Z]{2}">

                 Suit : Enum { clubs <key:"Clubs"> }
                 HeatingProcess : Choice
                 HotWaterHeating : HeatingProcess { hotWaterHeating }
                 SteamHeating : HeatingProcess { steamHeating }

                 Site : Dict { dis: Str }
                 Related : Dict
                 Address : Dict { city: Str }
                 Named : Dict { dis: Str }
                 Located : Dict { geoCity: Str }
                 NamedLocation : Named & Located
                 Heating : Dict
                 Cooling : Dict
                 ThermalProcess : Heating | Cooling

                 Asset : Dict {
                   *height: Number<minVal:0, maxVal:300>
                   *tracked: Marker
                 }

                 Equip : Asset <doc:"Line one\nLine \"two\" \\ dollar \$"> {
                   label: Str <nonEmpty, minSize:2, maxSize:40>
                   code: Code
                   count: Int <minVal:1, maxVal:60>
                   value: Number
                   enabled: Bool
                   commissioned: Date
                   observedAt: Time
                   timestamp: DateTime
                   source: Uri
                   zone: TimeZone
                   anything: Obj
                   suit: Suit
                   siteRef: Ref<of:Site>
                   related: MultiRef?<of:Related>
                   address: Address
                   names: List<of:Str, minSize:2, maxSize:3>
                   addresses: List<of:Address, nonEmpty>
                   heatingProcesses: HeatingProcess <multiChoice>
                   points: Query<of:Related, via:"related*">
                   equip
                   fixed: Str <invariant> "ok"
                   height: Int?<minVal:100>
                   tracked: Marker
                   unit: Unit <quantity:"temperature">
                   percent: Number <unit:"%">
                 }

                 @site1: Site { dis:"HQ" }
                 @related1: Related {}
                 @equip1: Equip {
                   label: "AHU-1"
                   code: Code "AB"
                   count: 7
                   value: 1.5
                   enabled: "true"
                   commissioned: 2026-08-18
                   observedAt: 02:30:00
                   timestamp: 2026-08-18T10:00:00Z
                   source: Uri "https://example.com/a?x=1&y=2"
                   zone: TimeZone "Chicago"
                   anything: "free"
                   suit: "Clubs"
                   siteRef: @site1
                   related: MultiRef { @related1 }
                   address: Address { city:"Richmond" }
                   names: {"first", "second"}
                   addresses: { Address { city:"Norfolk" } }
                   hotWaterHeating
                   steamHeating
                   equip
                   imported
                   unit: Unit "°F"
                   percent: Number "50%"
                 }|>

    first := export(src)
    second := export(src)
    verifyEq(first, second)

    equip := instanceBlock(first, "equip1")
    verify(equip.contains("<http://xeto.dev/rdf/tag#label> \"AHU-1\"^^xsd:string ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#observedAt> \"02:30:00\"^^xsd:time ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#timestamp> \"2026-08-18T10:00:00Z\"^^xsd:dateTime ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#source> \"https://example.com/a?x=1&y=2\"^^xsd:anyURI ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#anything> \"free\"^^xsd:string ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#siteRef> temp:site1 ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#address> ["), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#names> ("), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#heatingProcesses> temp:HotWaterHeating ;"), equip)
    verify(equip.contains("qudt:numericValue \"50.0\"^^xsd:double ;"), equip)
    verify(equip.contains("xetoRdf:hasMarker <http://xeto.dev/rdf/tag#imported> ;"), equip)
    verifyFalse(equip.contains("temp:Equip.points"), equip)

    firstName := equip.index("\"first\"^^xsd:string")
    secondName := equip.index("\"second\"^^xsd:string")
    verify(firstName != null && secondName != null && firstName < secondName, equip)
    verify(first.contains("rdfs:comment \"Line one\\nLine \\\"two\\\" \\\\ dollar \$\"@en"), first)
    verifyFalse(first.contains("sh:zeroOrMorePath <http://xeto.dev/rdf/tag#related>"), first)
    verify(first.contains("rdfs:subPropertyOf temp:Asset.height ;"), first)
    verify(first.contains("temp:Equip.tracked\n  a sys:Marker ;\n  rdfs:subPropertyOf temp:Asset.tracked ;"), first)
    verify(first.contains("rdfs:subClassOf temp:Named, temp:Located ;"), first)
    verify(first.contains("temp:Heating rdfs:subClassOf temp:ThermalProcess ."), first)
    verify(first.contains("temp:Cooling rdfs:subClassOf temp:ThermalProcess ."), first)
    verifyFalse(propertyShape(first, "Equip.zone").contains("sh:in"), first)
  }

  Void testAbstractScalarSlotRemainsDeferred()
  {
    verifyErrMsg(UnsupportedErr#, "RDF scalar datatype not supported: sys::Scalar")
    {
      export(Str<|Reading : Dict { value: Scalar }|>)
    }
  }

  Void testCustomScalarValues()
  {
    rdf := export(
      Str<|Code : Scalar <pattern:"[A-Z]+">
             ChildCode : Code <pattern:"[A-Z]{2}">
             Reading : Dict {
               code: Code
               child: ChildCode
               fixed: Code <invariant> "AB"
               opaque: Obj
               plain: Obj
               codes: List<of:ChildCode>
               version: Version
               bytes: Buf
               elapsed: Duration
             }
             @reading1: Reading {
               code: ChildCode "AB"
               child: "CD"
               opaque: ChildCode "EF"
               plain: "EF"
               codes: {ChildCode "GH"}
               version: "1.02.3"
               bytes: "+/8="
               elapsed: "2sec"
             }|>)

    verify(propertyShape(rdf, "Reading.child").contains("sh:and ("), rdf)
    verify(propertyShape(rdf, "Reading.fixed").contains("sh:hasValue \"AB\"^^temp:Code ;"), rdf)
    verify(propertyShape(rdf, "Reading.codes").contains("sh:datatype temp:ChildCode ;"), rdf)
    reading := instanceBlock(rdf, "reading1")
    ["code": "\"AB\"^^temp:Code",
     "child": "\"CD\"^^temp:ChildCode",
     "fixed": "\"AB\"^^temp:Code",
     "opaque": "\"EF\"^^temp:ChildCode",
     "plain": "\"EF\"^^xsd:string",
     "version": "\"1.2.3\"^^sys:Version",
     "bytes": "\"-_8\"^^sys:Buf",
     "elapsed": "\"2sec\"^^sys:Duration"].each |literal, field|
    {
      verify(reading.contains("<http://xeto.dev/rdf/tag#${field}> ${literal} ;"), reading)
    }
    verify(reading.contains("\"GH\"^^temp:ChildCode"), reading)
    verifyFalse(reading.contains("qudt:numericValue"), reading)
  }

  Void testUnmappedMetadataIsOmitted()
  {
    plain := export(Str<|Person : Dict { dis: Str }|>)
    annotated := export(
      Str<|+Spec { icon: Str? }

             Person : Dict <icon:"user"> {
               dis: Str <icon:"label">
             }|>)

    verifyEq(resourceBlock(annotated, "temp:Person"), resourceBlock(plain, "temp:Person"))
    verifyEq(resourceBlock(annotated, "temp:Person.dis"), resourceBlock(plain, "temp:Person.dis"))
    verifyFalse(annotated.contains("icon"), annotated)
  }

  Void testOtherCoreTypeInventory()
  {
    rdf := export(
      Str<|Failure : Err
             Envelope : Dict { failure: Failure? }|>)
    verify(rdf.contains("temp:Failure\n  a sys:Class ;"), rdf)
    verify(rdf.contains("rdfs:subClassOf sys:Err ;"), rdf)
    verify(propertyShape(rdf, "Envelope.failure").contains("sh:node temp:Failure-fields ;"), rdf)

    ["None", "NA", "Duration", "Version", "Buf", "Span", "Filter", "BuildVar", "LibDependVersions", "LibFilePattern"].each |type|
    {
      scalar := export("Holder : Dict { value: ${type} }")
      verify(propertyShape(scalar, "Holder.value").contains("sh:datatype sys:${type} ;"), scalar)
    }
    verifyUnsupported("Holder : Dict { value: Grid }", "RDF Grid mapping not supported")
    verifyUnsupported("Holder : Dict { value: Collection }", "RDF Collection mapping not supported")
    verifyUnsupported("Holder : Dict { value: Func }", "RDF Func mapping not supported")
    verifyUnsupported("Holder : Dict { value: Interface }", "RDF Interface mapping not supported")
    verifyUnsupported("Holder : Dict { value: Funcs }", "RDF Interface mapping not supported")
  }

  Void testClosureDiagnosticsFailClosed()
  {
    try
    {
      export(Str<|Node : Dict { parent: Ref<of:This> }|>)
      fail("Expected parent-relative Ref to fail closed")
    }
    catch (UnsupportedErr err)
    {
      verify(err.msg.contains("RDF parent-relative This mapping not supported for"), err.msg)
      verify(err.msg.endsWith("::Node.parent"), err.msg)
    }

    ns := createNamespace(["sys"])
    colonId := Etc.makeDict(["id":Ref("sys::op:bad"), "spec":Ref("sys::Dict")])
    buf := Buf()
    RdfExporter(ns, buf.out, Etc.dict0).start.instance(colonId).end
    verify(buf.flip.readAllStr.contains("#op:bad>"))

    unknownLibId := Etc.makeDict(["id":Ref("missing.lib::bad"), "spec":Ref("sys::Dict")])
    verifyErrMsg(UnsupportedErr#, "Concrete Xeto library version unavailable for missing.lib")
    {
      RdfExporter(ns, Buf().out, Etc.dict0).start.instance(unknownLibId).end
    }
  }

  Void testStructuredValueShapes()
  {
    rdf := export(
      Str<|Suit : Enum {
               clubs    <key:"Clubs">
               diamonds <key:"Diamonds">
             }

             Site : Dict
             Related : Dict
             Address : Dict { city: Str }

             Equip : Dict {
               suit: Suit
               siteRef: Ref<of:Site>
               related: MultiRef?<of:Related>
               address: Address
             }|>)

    suit := propertyShape(rdf, "Equip.suit")
    verify(suit.contains("sh:datatype temp:Suit ;"), suit)
    verify(suit.contains("sh:in (\"Clubs\"^^temp:Suit \"Diamonds\"^^temp:Suit) ;"), suit)
    verifyFalse(rdf.contains("temp:Suit.clubs"), rdf)
    suitClass := resourceBlock(rdf, "temp:Suit")
    verifyFalse(suitClass.contains("a sh:NodeShape"), suitClass)

    siteRef := propertyShape(rdf, "Equip.siteRef")
    verify(siteRef.contains("sh:nodeKind sh:IRI ;"), siteRef)
    verify(siteRef.contains("sh:class temp:Site ;"), siteRef)
    verify(siteRef.contains("sh:minCount 1 ;"), siteRef)
    verify(siteRef.contains("sh:maxCount 1 ;"), siteRef)

    related := propertyShape(rdf, "Equip.related")
    verify(related.contains("sh:nodeKind sh:IRI ;"), related)
    verify(related.contains("sh:class temp:Related ;"), related)
    verifyFalse(related.contains("sh:minCount"), related)
    verifyFalse(related.contains("sh:maxCount"), related)

    address := propertyShape(rdf, "Equip.address")
    verify(address.contains("sh:node temp:Address-fields ;"), address)
    verify(address.contains("sh:minCount 1 ;"), address)
    verify(address.contains("sh:maxCount 1 ;"), address)
  }

  Void testStructuredInstances()
  {
    rdf := export(
      Str<|Suit : Enum { clubs <key:"Clubs"> }

             Site : Dict
             Related : Dict
             Address : Dict { city: Str }

             Equip : Dict {
               dis: Str
               count: Int
               enabled: Bool
               commissioned: Date
               suit: Suit
               siteRef: Ref<of:Site>
               related: MultiRef?<of:Related>
               address: Address
               equip
             }

             Person : Dict { address: Address }

             @site1: Site {}
             @related1: Related {}
             @related2: Related {}

             @equip1: Equip {
               dis: "AHU-1"
               count: 7
               enabled: "true"
               commissioned: 2026-08-11
               suit: "Clubs"
               siteRef: @site1
               related: MultiRef { @related1, @related2 }
               address: Address { city: "Richmond" }
               nickname: "Air handler"
               imported
             }

             @person1: Person {
               address @address1: Address { city: "Norfolk" }
             }|>)

    equip := instanceBlock(rdf, "equip1")
    verify(equip.contains("a sys:Entity, temp:Equip ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#dis> \"AHU-1\"^^xsd:string ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#count> \"7\"^^xsd:integer ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#enabled> \"true\"^^xsd:boolean ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#commissioned> \"2026-08-11\"^^xsd:date ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#suit> \"Clubs\"^^temp:Suit ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#siteRef> temp:site1 ;"), equip)
    verifyEq(countMatches(equip, "<http://xeto.dev/rdf/tag#related> temp:"), 2)
    verifyFalse(equip.contains("sys:hasRefField temp:Equip.related ;"), equip)
    verifyFalse(equip.contains("sys:hasRefField temp:Equip.siteRef ;"), equip)
    verify(equip.contains("xetoRdf:hasMarker <http://xeto.dev/rdf/tag#equip> ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#address> ["), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#city> \"Richmond\"^^xsd:string ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#nickname> \"Air handler\"^^xsd:string ;"), equip)
    verify(equip.contains("xetoRdf:hasMarker <http://xeto.dev/rdf/tag#imported> ;"), equip)
    verifyFalse(equip.contains("rdfs:label"), equip)

    person := instanceBlock(rdf, "person1")
    verify(person.contains("<http://xeto.dev/rdf/tag#id> temp:address1 ;"), person)
    verifyFalse(person.contains("sys:hasRefField temp:Person.address"), person)
    address := instanceBlock(rdf, "address1")
    verify(address.contains("a sys:Entity, temp:Address ;"), address)
    verify(address.contains("<http://xeto.dev/rdf/tag#city> \"Norfolk\"^^xsd:string ;"), address)
  }

  Void testInheritedGlobalUriInstance()
  {
    rdf := exportWithOpts(
      Str<|Base : Dict {
               *baseUri: Uri
               *unused: Str
               *unusedMarker: Marker
             }

             Site : Base

             @site1: Site {
               baseUri: Uri "https://example.com/base/"
             }|>, Etc.makeDict(["instancesOnly":Marker.val]))

    verify(rdf.contains("<http://xeto.dev/rdf/tag#baseUri> \"https://example.com/base/\"^^xsd:anyURI ;"), rdf)
    verifyFalse(rdf.contains("unused"), rdf)
  }

  Void testChoiceShapesAndInstances()
  {
    rdf := export(
      Str<|HeatingProcess : Choice
             HotWaterHeating : HeatingProcess { hotWaterHeating }
             SteamHeating : HeatingProcess { steamHeating }

             RequiredEquip : Dict { heatingProcess: HeatingProcess }
             OptionalEquip : Dict { heatingProcess: HeatingProcess? }
             MultiEquip : Dict { heatingProcesses: HeatingProcess <multiChoice> }
             OptionalMultiEquip : Dict { heatingProcesses: HeatingProcess? <multiChoice> }

             @equip1: MultiEquip {
               hotWaterHeating
               steamHeating
             }|>)

    hotWater := resourceBlock(rdf, "temp:HotWaterHeating")
    verify(hotWater.contains("rdfs:subClassOf temp:HeatingProcess ;"), hotWater)
    verify(hotWater.contains("xetoRdf:hasMarker temp:HotWaterHeating.hotWaterHeating ;"), hotWater)
    verify(rdf.contains("temp:HotWaterHeating.hotWaterHeating\n  a sys:Marker ;"), rdf)

    required := propertyShape(rdf, "RequiredEquip.heatingProcess")
    verify(required.contains("sh:in (temp:HotWaterHeating temp:SteamHeating) ;"), required)
    verify(required.contains("sh:minCount 1 ;"), required)
    verify(required.contains("sh:maxCount 1 ;"), required)

    optional := propertyShape(rdf, "OptionalEquip.heatingProcess")
    verifyFalse(optional.contains("sh:minCount"), optional)
    verify(optional.contains("sh:maxCount 1 ;"), optional)

    multi := propertyShape(rdf, "MultiEquip.heatingProcesses")
    verify(multi.contains("sh:minCount 1 ;"), multi)
    verifyFalse(multi.contains("sh:maxCount"), multi)

    optionalMulti := propertyShape(rdf, "OptionalMultiEquip.heatingProcesses")
    verifyFalse(optionalMulti.contains("sh:minCount"), optionalMulti)
    verifyFalse(optionalMulti.contains("sh:maxCount"), optionalMulti)

    equip := instanceBlock(rdf, "equip1")
    verify(equip.contains("<http://xeto.dev/rdf/tag#heatingProcesses> temp:HotWaterHeating ;"), equip)
    verify(equip.contains("<http://xeto.dev/rdf/tag#heatingProcesses> temp:SteamHeating ;"), equip)
    verify(equip.contains("xetoRdf:hasMarker <http://xeto.dev/rdf/tag#hotWaterHeating>"), equip)
    verify(equip.contains("xetoRdf:hasMarker <http://xeto.dev/rdf/tag#steamHeating>"), equip)
    verifyFalse(equip.contains("xetoRdf:hasMarker temp:"), equip)
  }

  Void testLibraryProjectionProfiles()
  {
    src := Str<|Widget : Dict { widget }
                 @widget1: Widget {}|>
    schema := exportWithOpts(src, Etc.makeDict(["schemaOnly":Marker.val]))
    verify(schema.contains("temp:Widget\n  a sys:Class"), schema)
    verifyFalse(schema.contains("temp:widget1"), schema)

    instances := exportWithOpts(src, Etc.makeDict(["instancesOnly":Marker.val]))
    verify(instances.contains("temp:widget1"), instances)
    verify(instances.contains("xetoRdf:hasMarker <http://xeto.dev/rdf/tag#widget>"), instances)
    verifyFalse(instances.contains("a sh:NodeShape"), instances)
    verifyFalse(instances.contains("a owl:Ontology"), instances)

    verifyErrMsg(ArgErr#, "instancesOnly and schemaOnly are mutually exclusive")
    {
      exportWithOpts(src, Etc.makeDict([
        "instancesOnly":Marker.val,
        "schemaOnly":Marker.val,
      ]))
    }
  }

  Void testMixinInstancePropertyOwnership()
  {
    rdf := export(
      Str<|+Entity { orgRef: Ref<of:Org> }
             Org : Dict
             Employee : Entity

             @org1: Org {}
             @entity1: Entity { orgRef: @org1 }
             @employee1: Employee { orgRef: @org1 }|>)

    entity := instanceBlock(rdf, "entity1")
    verify(entity.contains("<http://xeto.dev/rdf/tag#orgRef> temp:org1 ;"), entity)
    verifyFalse(entity.contains("sys:hasRefField temp:Entity.orgRef ;"), entity)
    verifyFalse(entity.contains("sys:Entity.orgRef"), entity)

    employee := instanceBlock(rdf, "employee1")
    verify(employee.contains("<http://xeto.dev/rdf/tag#orgRef> temp:org1 ;"), employee)
    verifyFalse(employee.contains("sys:hasRefField temp:Entity.orgRef ;"), employee)
    verifyFalse(employee.contains("temp:Employee.orgRef"), employee)
  }

  Void testXetoIO()
  {
    ns := createNamespace(["sys", "hx"])
    a := Etc.makeDict(["id":Ref("hx::a"), "spec":Ref("sys::Entity")])
    b := Etc.makeDict(["id":Ref("hx::b"), "spec":Ref("sys::Entity")])

    // grid, dict list, and single dict all encode as instances
    rdf := ns.io.writeRdfToStr(Etc.makeDictsGrid(null, [a, b]))
    verifyEq(rdf.splitLines.findAll |line| { line.startsWith("@prefix hx:") }.size, 1)
    verify(rdf.contains("@prefix sys:"), rdf)
    verify(rdf.contains("@prefix xetoRdf:"), rdf)
    verify(rdf.contains("hx:a"), rdf)
    verify(rdf.contains("hx:b"), rdf)
    verifyEq(rdf, ns.io.writeRdfToStr([a, b]))
    verify(ns.io.writeRdfToStr(a).contains("hx:a"))

    // rdf encodes instances only
    verifyErr(UnsupportedErr#) { ns.io.writeRdfToStr("scalar") }

    // an unqualified ref such as a folio rec id requires the baseUri opt
    rec := Etc.makeDict(["id":Ref("p:demo:r:322de9c0-3157ae0e"), "spec":Ref("sys::Entity")])
    verifyErr(UnsupportedErr#) { ns.io.writeRdfToStr(rec) }
    opts := Etc.dict1("baseUri", `https://acme.com/api/demo/rec/`)
    rdf = ns.io.writeRdfToStr(rec, opts)
    verify(rdf.contains("<https://acme.com/api/demo/rec/p:demo:r:322de9c0-3157ae0e>"), rdf)

    // haystack fidelity carries an enum value as its Str key
    ph := createNamespace(["sys", "ph"])
    site := Etc.makeDict(["id":Ref("p:demo:r:site"), "spec":Ref("ph::Site"), "geoCountry":"US"])
    rdf = ph.io.writeRdfToStr(site, opts)
    verify(rdf.contains("\"US\"^^xsd:string"), rdf)

    // The record shape rejects these strings, even when their spelling is a valid key.
    bad := Etc.makeDict(["id":Ref("p:demo:r:site"), "spec":Ref("ph::Site"), "geoCountry":"XX"])
    verify(ph.io.writeRdfToStr(bad, opts).contains("\"XX\"^^xsd:string"))
  }

  Void testDirectInstanceFindsInstalledMixinProperty()
  {
    ns := createNamespace(["sys", "hx"])
    instance := Etc.makeDict([
      "id": Ref("hx::entity1"),
      "spec": Ref("sys::Entity"),
      "mod": DateTime("2026-08-26T12:00:00Z UTC")])
    buf := Buf()
    RdfExporter(ns, buf.out, Etc.dict0).start.instance(instance).end
    rdf := buf.flip.readAllStr

    verify(rdf.contains("<http://xeto.dev/rdf/tag#mod> \"2026-08-26T12:00:00Z\"^^xsd:dateTime ;"), rdf)
    verifyFalse(rdf.contains("sys:Entity.mod"), rdf)
  }

  Void testAmbiguousMixinInstancePropertyFailsClosed()
  {
    ns := createNamespace(["sys", "hx"])
    lib := ns.compileTempLib(
      Str<|+Entity { mod: DateTime? }
             @entity1: Entity { mod: 2026-08-26T12:00:00Z }|>)
    try
    {
      RdfExporter(ns, Buf().out, Etc.dict0).start.lib(lib).end
      fail("Expected ambiguous mixin instance property to fail closed")
    }
    catch (UnsupportedErr err)
    {
      verify(err.msg.startsWith("Ambiguous mixin property for sys::Entity.mod:"), err.msg)
      verify(err.msg.contains("hx::Entity.mod"), err.msg)
      verify(err.msg.contains("${lib.name}::Entity.mod"), err.msg)
    }
  }

  Void testMissingMixinTargetRejectedAtCompileBoundary()
  {
    ns := createNamespace(["sys"])
    try
    {
      ns.compileTempLib("+Missing { value: Str? }")
      fail("Expected missing mixin target to fail during compilation")
    }
    catch (XetoCompilerErr err)
    {
      verify(err.msg.contains("Unresolved spec: Missing"), err.msg)
    }
  }

  Void testMissingReferenceDoesNotExportTypeDefault()
  {
    rdf := export(
      Str<|Target : Dict
             Holder : Dict { targetRef: Ref<of:Target> }

             @holder1: Holder {}|>)

    holder := instanceBlock(rdf, "holder1")
    verifyFalse(holder.contains("Holder.targetRef"), holder)
  }

  Void testLexicalSerialization()
  {
    rdf := export(
      Str<|State : Enum {
               unusual <key:"line\n\"quoted\"\\slash Ω">
             }

             Reading : Dict <doc:"line\n\"quoted\"\\slash Ω"> {
               state: State
               large: Int <minVal:-9223372036854775808, maxVal:9223372036854775807>
               tiny: Number <minVal:1e-7, maxVal:1e20>
               ratio: Float <minVal:1e-7, maxVal:1e20>
               signedZero: Float
               notANumber: Float
               positiveInfinity: Float
               negativeInfinity: Float
             }

             @reading1: Reading {
               state: "line\n\"quoted\"\\slash Ω"
               large: 9223372036854775807
               tiny: 1e-7
               ratio: 1e-7
               signedZero: -0.0
               notANumber: "NaN"
               positiveInfinity: "INF"
               negativeInfinity: "-INF"
             }|>)

    verify(rdf.contains("\"line\\n\\\"quoted\\\"\\\\slash Ω\"^^temp:State"), rdf)
    verify(rdf.contains("rdfs:comment \"line\\n\\\"quoted\\\"\\\\slash Ω\"@en"), rdf)
    verify(rdf.contains("sh:minInclusive -9223372036854775808 ;"), rdf)
    verify(rdf.contains("sh:maxInclusive 9223372036854775807 ;"), rdf)
    verify(rdf.contains("sh:minInclusive \"1.0E-7\"^^xsd:double ;"), rdf)
    verify(rdf.contains("sh:maxInclusive \"1.0E20\"^^xsd:double ;"), rdf)
    verify(rdf.contains("\"1.0E-7\"^^xsd:double"), rdf)
    verify(rdf.contains("sh:datatype xsd:double ;"), rdf)
    verify(rdf.contains("sh:minInclusive \"1.0E-7\"^^xsd:double ;"), rdf)
    verify(rdf.contains("sh:maxInclusive \"1.0E20\"^^xsd:double ;"), rdf)
    verify(rdf.contains("\"1.0E-7\"^^xsd:double"), rdf)
    verify(rdf.contains("\"-0.0\"^^xsd:double"), rdf)
    verify(rdf.contains("\"NaN\"^^xsd:double"), rdf)
    verify(rdf.contains("\"INF\"^^xsd:double"), rdf)
    verify(rdf.contains("\"-INF\"^^xsd:double"), rdf)

    controlRdf := export("Controlled : Dict <doc:\"backspace\\u0008 form-feed\\u000C control\\u0001\">")
    verify(controlRdf.contains("rdfs:comment \"backspace\\b form-feed\\f control\\u0001\"@en"), controlRdf)

    ns := createNamespace(["sys"])
    sysVersion := ns.lib("sys").version
    ["sys::tail.", "sys::name~one", "sys::op:name"].each |id|
    {
      instance := Etc.makeDict(["id":Ref(id), "spec":Ref("sys::Dict")])
      buf := Buf()
      RdfExporter(ns, buf.out, Etc.dict0).start.instance(instance).end
      rendered := buf.flip.readAllStr
      verify(rendered.contains("<http://xeto.dev/rdf/sys-${sysVersion}#"), rendered)
    }
  }

  Void testNumberSpecialValuesUseDouble()
  {
    rdf := export(
      "Reading : Dict { nan: Number, pos: Number, neg: Number }\n" +
      "@reading1: Reading { nan: \"NaN\", pos: \"INF\", neg: \"-INF\" }")
    verify(rdf.contains("\"NaN\"^^xsd:double"), rdf)
    verify(rdf.contains("\"INF\"^^xsd:double"), rdf)
    verify(rdf.contains("\"-INF\"^^xsd:double"), rdf)
  }

  Void testNaNFloatBoundFailsClosed()
  {
    verifyUnsupportedFragments(
      "Reading : Dict { value: Float <minVal:\"NaN\"> }",
      ["Invalid numeric metadata for", "Reading.value.minVal", "NaN is not an ordered bound"])
  }

  Void testListShapesAndInstances()
  {
    rdf := export(
      Str<|Address : Dict { city: Str }

             Batch : Dict {
               names: List <of:Str, minSize:2, maxSize:3>
               numbers: List <of:Number, nonEmpty>
               addresses: List <of:Address>
             }

             @batch1: Batch {
               names: {"alpha", "beta"}
               numbers: {1, 2.5}
               addresses: {
                 Address { city: "Richmond" },
                 Address { city: "Norfolk" }
               }
             }|>)

    names := propertyShape(rdf, "Batch.names")
    verify(names.contains("sh:path ( [ sh:zeroOrMorePath rdf:rest ] rdf:first ) ;"), names)
    verify(names.contains("sh:datatype xsd:string ;"), names)
    verify(rdf.contains("sh:path [ sh:zeroOrMorePath rdf:rest ] ;"), rdf)
    verify(rdf.contains("sh:minCount 3 ;"), rdf)
    verify(rdf.contains("sh:maxCount 4 ;"), rdf)

    numbers := propertyShape(rdf, "Batch.numbers")
    verify(numbers.contains("sh:datatype xsd:double ;"), numbers)
    verify(rdf.contains("sh:minCount 2 ;"), rdf)

    addresses := propertyShape(rdf, "Batch.addresses")
    verify(addresses.contains("sh:node temp:Address-fields ;"), addresses)

    batch := instanceBlock(rdf, "batch1")
    alpha := batch.index("\"alpha\"^^xsd:string")
    beta  := batch.index("\"beta\"^^xsd:string")
    verify(alpha != null && beta != null && alpha < beta, batch)
    verify(batch.contains("\"1.0\"^^xsd:double"), batch)
    verify(batch.contains("\"2.5\"^^xsd:double"), batch)
    richmond := batch.index("\"Richmond\"^^xsd:string")
    norfolk  := batch.index("\"Norfolk\"^^xsd:string")
    verify(richmond != null && norfolk != null && richmond < norfolk, batch)
  }

  Void testQueryPropertyPaths()
  {
    rdf := export(
      Str<|Equip : Dict {
               points: Query<of:Point, inverse:"Point.equips">
               plain: Query<of:Point>
             }

             Point : Dict {
               equipRef: Ref<of:Equip>
               equips: Query<of:Equip, via:"equipRef+">
             }

             @equip1: Equip {}
             @point1: Point { equipRef: @equip1 }|>)

    verifyFalse(rdf.contains("sh:oneOrMorePath"), rdf)
    verifyFalse(rdf.contains("sh:inversePath"), rdf)
    verifyFalse(rdf.contains("sh:path temp:Equip.plain"), rdf)
    verify(propertyShape(rdf, "Point.equipRef").contains("sh:minCount 1"))

    point := instanceBlock(rdf, "point1")
    verify(point.contains("<http://xeto.dev/rdf/tag#equipRef> temp:equip1 ;"), point)
    verifyFalse(point.contains("sys:hasRefField temp:Point.equipRef ;"), point)
    equip := instanceBlock(rdf, "equip1")
    verifyFalse(equip.contains("temp:Equip.points"), equip)
  }

  Void testQueryPathValidation()
  {
    body := export(Str<|Point : Dict
                        Holder : Dict { values: Query { point: Point? } }|>)
    verify(body.contains("temp:Holder.values\n  a rdf:Property"), body)
    verifyFalse(body.contains("sh:targetClass temp:Holder"), body)

    verifyUnsupportedFragments(
      Str<|Point : Dict
           Holder : Dict {
             values: Query<of:Point, via:"pointRef", inverse:"Point.values">
           }|>, ["Holder.values", "cannot declare both via and inverse"])

    verifyUnsupportedFragments(
      Str<|Point : Dict
           Holder : Dict { values: Query<of:Point, via:""> }|>,
      ["Empty query path", "Holder.values"])
    verifyUnsupportedFragments(
      Str<|Point : Dict
           Holder : Dict { values: Query<of:Point, inverse:""> }|>,
      ["Empty query path", "Holder.values"])

    verifyUnsupportedFragments(
      Str<|Point : Dict
           Holder : Dict { values: Query<of:Point, via:"pointRef++"> }|>,
      ["Invalid query path", "Holder.values", "pointRef++"])
    verifyUnsupportedFragments(
      Str<|Point : Dict
           Holder : Dict {
             values: Query<of:Point, inverse:"Point.equipRef+">
           }|>, ["Invalid query path", "Holder.values", "Point.equipRef+"])

    verifyUnsupportedFragments(
      Str<|Equip : Dict {
             points: Query<of:Point, inverse:"Point.equips">
           }
           Point : Dict { equips: Query<of:Equip> }|>,
      ["Equip.points", "must reference a via query", "Point.equips"])

    rdf := export(
      Str<|Equip : Dict {
               points: Query<of:Point, inverse:"Point.equipRef">
             }
             Point : Dict { equipRef: Ref<of:Equip, maybe> }|>)
    verifyFalse(rdf.contains("sh:inversePath"), rdf)
  }

  Void testUnsupportedListItemTypesFailClosed()
  {
    try
    {
      export(Str<|Color : Enum { red }
                   Foo : Dict { colors: List <of:Color> }|>)
      fail("Expected unsupported enum list item")
    }
    catch (UnsupportedErr err)
    {
      verify(err.msg.contains("Foo.colors: enum item type"), err.msg)
      verify(err.msg.endsWith("::Color"), err.msg)
    }

    try
    {
      export(Str<|Foo : Dict { refs: List <of:Ref> }|>)
      fail("Expected unsupported reference list item")
    }
    catch (UnsupportedErr err)
    {
      verify(err.msg.contains("Foo.refs: reference item type sys::Ref"), err.msg)
    }
  }

  Void testUnitAndQuantityShapesAndInstances()
  {
    rdf := export(
      Str<|Reading : Dict {
               unit: Unit <quantity:"temperature">
               percent: Number <unit:"%", minVal:0, maxVal:100>
               power: Number <quantity:"power">
               currency: Unit <quantity:"currency">
             }

             @reading1: Reading {
               unit: Unit "°F"
               percent: Number "50%"
               power: Number "1kW"
               currency: Unit "\$"
             }|>)

    verify(rdf.contains("sh:path <http://xeto.dev/rdf/tag#unit> ;\n    sh:class qudt:Unit ;"), rdf)
    verify(rdf.contains("sh:hasValue quantitykind:Temperature"), rdf)
    verify(rdf.contains("sh:path <http://xeto.dev/rdf/tag#percent> ;\n    sh:minCount 1 ;"), rdf)
    verify(rdf.contains("sh:class qudt:QuantityValue ;"), rdf)
    verify(rdf.contains("sh:path qudt:numericValue ;"), rdf)
    verify(rdf.contains("sh:minInclusive \"0.0\"^^xsd:double ;"), rdf)
    verify(rdf.contains("sh:maxInclusive \"100.0\"^^xsd:double ;"), rdf)
    verify(rdf.contains("sh:path qudt:unit ;"), rdf)
    verify(rdf.contains("sh:hasValue unit:PERCENT ;"), rdf)
    verify(rdf.contains("sh:hasValue quantitykind:Power"), rdf)

    reading := instanceBlock(rdf, "reading1")
    verify(reading.contains("<http://xeto.dev/rdf/tag#unit> unit:DEG_F ;"), reading)
    verify(reading.contains("qudt:numericValue \"50.0\"^^xsd:double ;"), reading)
    verify(reading.contains("qudt:unit unit:PERCENT"), reading)
    verify(reading.contains("qudt:numericValue \"1.0\"^^xsd:double ;"), reading)
    verify(reading.contains("qudt:unit unit:KiloW"), reading)
    verify(reading.contains("<http://xeto.dev/rdf/tag#currency> currency:USD ;"), reading)

    // QUDT ontology facts are external validation inputs, not copied output.
    verifyFalse(rdf.contains("unit:DEG_F a qudt:Unit"), rdf)
    verifyFalse(rdf.contains("quantitykind:Temperature skos:broader"), rdf)
  }

  Void testUnmappedUnitFailsClosed()
  {
    verifyErrMsg(UnsupportedErr#, "No reviewed QUDT mapping for Xeto unit 'centum_cubic_feet_natural_gas'")
    {
      export(
        Str<|Reading : Dict { unit: Unit }
               @reading1: Reading { unit: Unit "Ccf_natural_gas" }|>)
    }
  }

  private Str export(Str src)
  {
    return exportWithOpts(src, Etc.dict0)
  }

  private Str exportWithOpts(Str src, Dict opts)
  {
    ns  := createNamespace(["sys"])
    lib := ns.compileTempLib(src)
    buf := Buf()
    RdfExporter(ns, buf.out, opts).start.lib(lib).end
    return buf.flip.readAllStr.replace(lib.name, "temp")
  }

  private Str propertyShape(Str rdf, Str property)
  {
    field := property.split('.').last
    path := "<http://xeto.dev/rdf/tag#$field>"
    rdf = resourceBlock(rdf, "temp:" + property.split('.').first + "-fields a sh:NodeShape ;")
    start := rdf.index("sh:path $path ;")
    if (start == null) throw Err("Missing property shape for ${property}")
    close := "  ] ;"
    end := rdf.index(close, start)
    if (end == null) throw Err("Unterminated property shape for ${property}")
    return rdf[start..<(end + close.size)]
  }

  private Str instanceBlock(Str rdf, Str id)
  {
    start := rdf.index("temp:${id}\n")
    if (start == null) throw Err("Missing instance ${id}")
    end := rdf.index("\n.\n", start)
    if (end == null) throw Err("Unterminated instance ${id}")
    return rdf[start..<(end + 3)]
  }

  private Str resourceBlock(Str rdf, Str resource)
  {
    start := rdf.index("${resource}\n")
    if (start == null) throw Err("Missing resource ${resource}")
    end := rdf.index("\n.\n", start)
    if (end == null) throw Err("Unterminated resource ${resource}")
    return rdf[start..<(end + 3)]
  }

  private Void verifyUnsupported(Str src, Str expected)
  {
    try
    {
      export(src)
      fail("Expected unsupported RDF mapping: ${src}")
    }
    catch (UnsupportedErr err)
    {
      verify(err.msg.contains(expected), err.msg)
    }
  }

  private Void verifyUnsupportedFragments(Str src, Str[] expected)
  {
    try
    {
      export(src)
      fail("Expected unsupported RDF mapping: ${src}")
    }
    catch (UnsupportedErr err)
    {
      expected.each |fragment| { verify(err.msg.contains(fragment), err.msg) }
    }
  }

  private Int countMatches(Str source, Str match)
  {
    count := 0
    offset := 0
    while (true)
    {
      found := source.index(match, offset)
      if (found == null) return count
      count++
      offset = found + match.size
    }
    return count
  }

//////////////////////////////////////////////////////////////////////////
// RdfQudtMap
//////////////////////////////////////////////////////////////////////////

  Void testRdfQudtMap()
  {
    map := RdfQudtMap.load
    verifyEq(map.unit(Unit.fromStr("°F")), "unit:DEG_F")
    verifyEq(map.unit(Unit.fromStr("\$")), "currency:USD")
    verifyEq(map.quantity(UnitQuantity.temperature), ["Temperature"])
    verifyEq(map.quantity(UnitQuantity.energy), ["Energy", "MomentOfForce", "Torque"])

    verifyErrMsg(UnsupportedErr#,
      "No reviewed QUDT mapping for Xeto unit 'centum_cubic_feet_natural_gas'")
    {
      map.unit(Unit.fromStr("Ccf_natural_gas"))
    }

    map = RdfQudtMap.load
    lib := XetoEnv.cur.resolveNamespace(["sys.rdf"]).lib("sys.rdf")
    units := readProps(lib, `/qudt-units.props`)
    quantities := readProps(lib, `/qudt-quantities.props`)

    units.each |target, name|
    {
      unit := Unit.fromStr(name, false)
      verifyNotNull(unit, "Unknown canonical Xeto unit: $name")
      verifyEq(unit.name, name)
      verifyQudtNames(name, [target])
      quantity := UnitQuantity.unitToQuantity[unit]
      verifyNotNull(quantity, "Xeto unit has no runtime quantity: $name")
      prefix := quantity == UnitQuantity.currency ? "currency" : "unit"
      verifyEq(map.unit(unit), "${prefix}:${target}")
    }

    quantities.each |targets, name|
    {
      quantity := UnitQuantity.fromStr(name, false)
      verifyNotNull(quantity, "Unknown Xeto quantity: $name")
      names := targets.split(',').map |target->Str| { target.trim }
      verify(!names.isEmpty, "No QUDT targets for $name")
      verify(names.all |Str target->Bool| { !target.isEmpty }, "Empty QUDT target for $name")
      verifyEq(names.unique.size, names.size, "Duplicate QUDT target for $name")
      verifyQudtNames(name, names)
      verifyEq(map.quantity(quantity), names)
    }
  }

  private Str:Str readProps(Lib lib, Uri uri)
  {
    return (Str:Str)lib.files.get(uri).read |in| { in.readProps }
  }

  private Void verifyQudtNames(Str xetoName, Str[] qudtNames)
  {
    qudtNames.each |qudtName|
    {
      verify(qudtLocalName.matches(qudtName),
        "Invalid QUDT target '$qudtName' for '$xetoName'")
    }
  }

  private static const Regex qudtLocalName := Regex<|[A-Za-z_][A-Za-z0-9._-]*|>

}

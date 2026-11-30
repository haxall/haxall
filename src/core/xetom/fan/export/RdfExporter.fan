//
// Copyright (c) 2024, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   8 Aug 2024  Brian Frank  Creation
//

using xeto
using haystack

**
** RDF Turtle Exporter
**
@Js
class RdfExporter : Exporter
{

//////////////////////////////////////////////////////////////////////////
// Constructor
//////////////////////////////////////////////////////////////////////////

  new make(MNamespace ns, OutStream out, Dict opts) : super(ns, out, opts)
  {
    checkNamespacePrefixes(ns)
    this.instancesOnly = opts.has("instancesOnly")
    this.schemaOnly = opts.has("schemaOnly")
    this.baseUri = opts["baseUri"]?.toStr
    if (instancesOnly && schemaOnly)
      throw ArgErr("instancesOnly and schemaOnly are mutually exclusive")
    if (baseUri != null)
    {
      if (baseUri.startsWith(tagNamespace))
        throw ArgErr("project baseUri $baseUri starts with ${tagNamespace}, which is reserved for field names")
      ns.versions.each |v| { checkProjectNamespace(v.name, v.version) }
    }
  }

//////////////////////////////////////////////////////////////////////////
// API
//////////////////////////////////////////////////////////////////////////

  private static const Str tagNamespace := "http://xeto.dev/rdf/tag#"
  internal static Str tagIri(Str name) { tagNamespace + Uri.encodeToken(name, Uri.sectionFrag) }

  internal static const Str rdfNamespace := "http://xeto.dev/rdf#"

  private static const Str:Str vocabularyNamespaces := [
    "xetoRdf":rdfNamespace,
    "owl":"http://www.w3.org/2002/07/owl#",
    "rdf":"http://www.w3.org/1999/02/22-rdf-syntax-ns#",
    "rdfs":"http://www.w3.org/2000/01/rdf-schema#",
    "xsd":"http://www.w3.org/2001/XMLSchema#",
    "sh":"http://www.w3.org/ns/shacl#",
    "skos":"http://www.w3.org/2004/02/skos/core#",
    "qudt":"http://qudt.org/schema/qudt/",
    "unit":"http://qudt.org/vocab/unit/",
    "currency":"http://qudt.org/vocab/currency/",
    "quantitykind":"http://qudt.org/vocab/quantitykind/",
  ]

  override This start()
  {
    return this
  }

  override This end()
  {
    return this
  }

  override This lib(Lib lib)
  {
    prepareLibrary(lib)
    if (instancesOnly)
    {
      lib.instances.each |x| { instance(x) }
      return this
    }

    validateSealedNamespace(lib)
    types := lib.types.list
    ontologyDef(lib)

    if (isSys)
    {
      types = types.dup.moveTo(types.find { it.name == "Obj" }, 0)
    }

    types.each |x| { if (!XetoUtil.isAutoName(x.name)) cls(ns.specx(x)) }
    queryMemberClasses(lib)

    // A mixin contributes to its target's effective shape; it is not an RDF
    // class of its own. Emit each affected target once with all namespace
    // mixins applied, while its contributed slots retain their own qnames.
    mixinTargets := Str:Spec[][:]
    lib.mixins.each |contribution|
    {
      target := contribution.base
      if (target == null)
        throw UnsupportedErr("Mixin contribution ${contribution.qname} has no target spec")

      // +Spec declares metadata rather than application data. Known metadata
      // is consumed by its mapping rule; metadata without a rule is omitted.
      if (target.qname == "sys::Spec") return

      mixinTargets.getOrAdd(target.qname) { Spec[,] }.add(contribution)
    }
    mixinTargets.each |contributions, targetQname|
    {
      target := ns.spec(targetQname, false)
      if (target == null) target = contributions.first.base
      if (target == null) throw UnsupportedErr("Mixin target not found: ${targetQname}")
      mixinShape(target, contributions)
    }
    writeQuantityShape
    writeUnitNameShape
    quantityKeys.keys.sort.each |key|
    {
      qname("sys::UnitQuantity.$key").w(" a ").qname("sys::UnitQuantity")
        .w(" ; rdfs:label ").literal(key).w("@en .").nl
      qudt.quantityLinks(UnitQuantity.fromStr(key)).each |target|
      {
        qname("sys::UnitQuantity.$key").w(" rdfs:seeAlso quantitykind:").w(target).w(" .").nl
      }
    }
    if (!schemaOnly) lib.instances.each |x| { instance(x) }
    return this
  }

  override This spec(Spec spec)
  {
    prepareLibrary(spec.lib)
    if (spec.isType)
    {
      cls(spec)
      queryMemberClasses(spec.lib)
      writeUnitNameShape
      return this
    }
    if (spec.isGlobal) return global(spec)
    throw UnsupportedErr("RDF export target is neither a type nor a global: ${spec.qname}")
  }

  ** Member ancestry is vocabulary, not execution of Query-body constraints.
  private Void queryMemberClasses(Lib lib)
  {
    libraries := ns.libs.dup
    if (!libraries.contains(lib)) libraries.add(lib)
    RdfQueryCompiler.recordDefinitions(libraries)
      .findAll |s| { s.parent?.isQuery == true }
      .sort |a, b| { a.qname <=> b.qname }
      .each |member|
      {
        qname(member.qname).w(" a rdfs:Class ; rdfs:subClassOf ")
          .qname(member.base.qname).w(" .").nl
      }
  }

  ** Compile only the requested type and nested shape dependencies using the
  ** schema exporter's existing constraints, with no automatic record targets.
  internal This queryResultShapes(Spec resultType)
  {
    this.resultConstraints = true
    this.curLib = resultType.lib
    validateNamespaceVersions(resultType.lib)
    prefixDefs(resultType.lib)
    pendingResultShapes.add(resultType)
    emitted := Str:Bool[:]
    while (!pendingResultShapes.isEmpty)
    {
      type := pendingResultShapes.removeAt(0)
      if (emitted.containsKey(type.qname)) continue
      emitted[type.qname] = true
      this.fieldConstraintsByTag = type.isSugar
      // This document always declares the explicit sys prefix, not a default prefix.
      this.isSys = false
      w(nodeShapeRef(type.qname)).w(" a sh:NodeShape ;").nl
      slots := ns.specx(type).slots.list.map |Spec s->Spec|
      {
        instanceSlot(type, s.name, ns.libs) ?: s
      }
      props := slots.findAll |Spec s->Bool| { !s.isMarker }
      markers := slots.findAll |Spec s->Bool| { s.isMarker }
      typeConstraints(type, props, markers)
      endFieldShape
    }
    writeQuantityShape
    writeUnitNameShape
    return this
  }

  private Str nodeShapeRef(Str name)
  {
    if (!resultConstraints) return qnameToUri(name) + (name == "sys::UnitQuantityShape" ? "" : "-fields")
    lib := requireQNameLibrary(name, "result shape")
    split := name.index("::") ?: throw UnsupportedErr("Invalid result shape name: $name")
    if (resultConstraints && name != "sys::UnitQuantityShape")
      pendingResultShapes.add(ns.spec(name, false) ?: lib.spec(name[split+2..-1]))
    return "<${libUri(lib)}#${name[split+2..-1]}/constraints>"
  }

  private Void writeQuantityShape()
  {
    if (quantityKeys.isEmpty) return
    w(nodeShapeRef("sys::UnitQuantityShape")).w(" a sh:NodeShape ;").nl
    w("  sh:nodeKind sh:IRI ;").nl
    w("  sh:in (")
    quantityKeys.keys.sort.each |key, i|
    {
      if (i > 0) w(" ")
      qname("sys::UnitQuantity.$key")
    }
    w(") .").nl
  }

//////////////////////////////////////////////////////////////////////////
// Preludes
//////////////////////////////////////////////////////////////////////////

  ** Generate prefixes for libraries dependencies
  private Void prefixDefs(Lib? lib := null)
  {
    if (lib != null)
    {
      // A temporary library need not be in the exporter's active namespace.
      checkLibraryPrefix(lib.name)
      w("# baseURI: ").w(libUri(lib)).nl
      nl
    }
    vocabularyNamespaces.keys.sort.each |label|
    {
      w("@prefix ").w(label).w(": <").w(vocabularyNamespaces[label]).w("> .").nl
    }
    // Effective shapes may contain slots contributed by any active namespace
    // library, including mixins whose owner is not a direct dependency.
    // Declare every active prefix so all emitted qnames are valid Turtle.
    libs := ns.libs.dup.sort |a, b| { a.name <=> b.name }
    libs.each |x| { prefixDef(x) }
    if (lib != null && !libs.any |x| { x.name == lib.name }) prefixDef(lib)
    nl
    wrotePrefixes = true
  }

  internal static Void checkNamespacePrefixes(Namespace ns)
  {
    ns.versions.each |v| { checkLibraryPrefix(v.name) }
  }

  internal static Void checkLibraryPrefix(Str name)
  {
    uri := vocabularyNamespaces[name]
    if (uri != null)
      throw UnsupportedErr("Cannot export Xeto library '$name': prefix '${name}:' is reserved for <$uri>. Please report this conflict to the Haxall team.")
  }

  ** Generate prefix declaration for given library
  private Void prefixDef(Lib lib)
  {
    w("@prefix ").prefix(lib.name).w(": <").w(libUri(lib)).w("#> .").nl
  }

  ** Generate ontology def
  private Void ontologyDef(Lib lib)
  {
    w("<").w(libUri(lib)).w("> a owl:Ontology ;").nl
    w("rdfs:label \"").w(lib.name).w(" Ontology\"@en ;")
    if (!lib.depends.isEmpty)
    {
      nl.w("owl:imports ")
      lib.depends.each |x, i|
      {
        if (i > 0) w(",").nl.w(Str.spaces(12))
        w("<").w(libUri(requireLibrary(x.name))).w(">")
      }
    }
    nl.w(".").nl
    nl
  }

  ** Extra definitions in the sys library
  private This sysDefs()
  {
    w(
    Str<|sys:Class
           a rdfs:Class ;
           a sh:NodeShape ;
           rdfs:comment "Xeto meta class" ;
           rdfs:label "Class"@en ;
           rdfs:subClassOf rdfs:Class ;
         .
  |>)
  }

//////////////////////////////////////////////////////////////////////////
// Definitions
//////////////////////////////////////////////////////////////////////////

  private This cls(Spec x)
  {
    // Include the shared sys vocabulary when exporting the root type on its own.
    if (x.qname == "sys::Obj") sysDefs
    // Vocabulary is declared from slotsOwn below, but validation uses the
    // effective slot view so subclasses receive inherited constraints.
    props   := Spec[,]
    markers := Spec[,]
    x.slots.each |s|
    {
      if (s.isMarker) markers.add(s)
      else props.add(s)
    }
    hasShape := !x.isEnum &&
                ((x.isCompound && x.isOr) || !props.isEmpty || markers.any |s| { !s.isMaybe })

    qname(x.qname).nl

    // classes
    w("  a sys:Class ;").nl
    w("  a rdfs:Class ;").nl
    if (isCustomScalar(x)) w("  a rdfs:Datatype ;").nl

    // Classes with effective constraints are also SHACL node shapes.
    if (hasShape) w("  a sh:NodeShape ;").nl

    // Intersections are subclasses of every member. Unions reverse that
    // relationship below so each member is a subclass of the union.
    if (x.isCompound && x.isAnd)
    {
      w("  rdfs:subClassOf ")
      x.bases.each |base, i|
      {
        if (i > 0) w(", ")
        qname(base.qname)
      }
      w(" ;").nl
    }
    else if (!(x.isCompound && x.isOr))
    {
      if (x.base != null) w("  rdfs:subClassOf ").qname(x.base.qname).w(" ;").nl
      else  w("  rdfs:subClassOf rdfs:Resource ;").nl
    }

    // label and comment properties
    labelAndDoc(x)

    // Enum values are RDF string literals constrained by sh:in; they are not
    // vocabulary individuals of their own.
    if (x.isEnum)
    {
      w(".").nl
      return this
    }

    // Marker ownership includes optional and inherited markers. Only required
    // markers add a SHACL hasValue constraint.
    markers.each |s| { hasMarker(s) }
    if (hasShape)
    {
      w("  sh:targetClass ").qname(x.qname).w(" ;").nl
      if (x.isCompound && x.isOr) w("  sh:nodeKind sh:BlankNodeOrIRI ;").nl
      if (!props.isEmpty || markers.any |s| { !s.isMaybe })
      {
        lookupFieldShape(x)
        fieldConstraints(x, props, markers)
      }
    }

    endFieldShape

    // generate slot properties
    x.slotsOwn.each |s|
    {
      slot(s)
    }
    x.globalsOwn.each |g| { global(g) }

    if (x.isCompound && x.isOr)
    {
      x.bases.each |member|
      {
        qname(member.qname).w(" rdfs:subClassOf ").qname(x.qname).w(" .").nl
      }
    }

    return this
  }

  ** Shared constraints for schema export and query-result conformance.
  private Void lookupFieldShape(Spec type)
  {
    fields := nodeShapeRef(type.qname)
    w("  sh:or ( [ sh:not [ sh:class xetoRdf:Record ] ] ")
    if (type.isOr)
    {
      libraries := ns.libs.dup
      if (!libraries.contains(curLib)) libraries.add(curLib)
      inheritors := RdfQueryCompiler.recordDefinitions(libraries)
        .findAll |candidate| { inheritsFieldsFrom(candidate, type) }
        .sort |a, b| { a.qname <=> b.qname }
      w("[ sh:not [ sh:property [ sh:path sys:spec ; sh:in ( ")
      inheritors.each |candidate| { qname(candidate.qname).w(" ") }
      w(") ; sh:minCount 1 ] ] ] ")
    }
    w("[ sh:node ").w(fields).w(" ] ) .").nl
    w(fields).w(" a sh:NodeShape ;").nl
  }

  private Void typeConstraints(Spec x, Spec[] props, Spec[] markers)
  {
    if (x.isCompound && x.isOr)
    {
      w("  sh:nodeKind sh:BlankNodeOrIRI ;").nl
    }
    fieldConstraints(x, props, markers)
  }

  ** Apply the same field contract to type shapes and mixin contributions.
  private Void fieldConstraints(Spec x, Spec[] props, Spec[] markers)
  {
    previousByTag := fieldConstraintsByTag
    fieldConstraintsByTag = resultConstraints || x.isSugar
    props.each |s| { propShape(s) }
    markers.each |s| { if (!s.isMaybe) markerShape(s) }
    fieldConstraintsByTag = previousByTag
  }

  private Void endFieldShape()
  {
    w(".").nl
    pendingMultiRefLists.each |definition| { w(definition).nl }
    pendingMultiRefLists.clear
  }

  ** The link path and the empty marker's sh:in use the same RDF list.
  private Str sharedMultiRefList(Str[] properties)
  {
    head := "_:multiRefAliases.${curLib.name}.${multiRefListCount++}"
    rest := properties[1..-1].join(" ")
    pendingMultiRefLists.add("$head rdf:first ${properties.first} ; rdf:rest ( $rest ) .")
    return head
  }

  ** Field inheritance excludes membership through a union's alternatives.
  private static Bool inheritsFieldsFrom(Spec candidate, Spec target)
  {
    if (candidate.qname == target.qname) return true
    if (candidate.isAnd && candidate.ofs(false) != null &&
        candidate.ofs.any |base| { inheritsFieldsFrom(base, target) }) return true
    return candidate.base != null && inheritsFieldsFrom(candidate.base, target)
  }

  ** Emit only this library's contribution to a dependency-owned target. The
  ** dependency graph owns the target class and its original constraints;
  ** this graph adds a SHACL shape with contributor-owned properties.
  private Void mixinShape(Spec target, Spec[] contributions)
  {
    props   := Spec[,]
    markers := Spec[,]
    contributions.each |contribution|
    {
      contribution.slotsOwn.each |slot|
      {
        if (slot.isMarker) markers.add(slot)
        else props.add(slot)
      }
    }

    if (!props.isEmpty || markers.any |slot| { !slot.isMaybe })
    {
      qname(target.qname).nl
      w("  a sh:NodeShape ;").nl
      markers.each |slot| { hasMarker(slot) }
      w("  sh:targetClass ").qname(target.qname).w(" ;").nl
      lookupFieldShape(target)
      fieldConstraints(target, props, markers)
      endFieldShape
    }

    contributions.each |contribution|
    {
      contribution.slotsOwn.each |slot| { this.slot(slot) }
      contribution.globalsOwn.each |globalSlot| { global(globalSlot) }
    }
  }

  private Void hasMarker(Spec slot)
  {
    w("  xetoRdf:hasMarker ").qname(slot.qname).w(" ;").nl
  }

  private Void markerShape(Spec slot)
  {
    w("  sh:property [").nl
    w("    sh:path xetoRdf:hasMarker ;").nl
    if (fieldConstraintsByTag)
    {
      // A Choice selection marker can be stored only under its shared tag.
      properties := resultFieldProperties(slot.name).add("<" + tagIri(slot.name) + ">")
      w("    sh:qualifiedValueShape [ sh:in ( ").w(properties.join(" ")).w(" ) ] ; sh:qualifiedMinCount 1 ;").nl
    }
    else
      w("    sh:hasValue ").qname(slot.qname).w(" ;").nl
    w("  ] ;").nl
  }

  ** Sugar can validate records declared with its anchor or an equivalent sugar.
  ** Their stored tags use their own property identities, not this shape's owner.
  private Str[] resultFieldProperties(Str tag)
  {
    libraries := Str:Lib[:]
    ns.libs.each |lib| { libraries[lib.name] = lib }
    libraries[curLib.name] = curLib
    properties := Str:Bool[:]
    // Body members can occur as runtime record types, including when their
    // stored tag is an undeclared/global value. Use the same definition closure
    // as selection, rather than omitting members from reusable sugar shapes.
    RdfQueryCompiler.recordDefinitions(libraries.vals).each |type|
    {
      if (!RdfQueryResultShaclShapes.isRecordType(type)) return
      ids := instancePropertiesForTag(type, tag, libraries.vals)
      ids.each |id|
      {
        sep := id.index("::")
        owner := libraries[id[0..<sep]]
        properties["<${libUri(owner)}#${id[sep+2..-1]}>"] = true
      }
    }
    return properties.keys.sort
  }

  private Void propShape(Spec slot)
  {
    type := slot.type
    if (type.isThis || ((type.isRef || type.isMultiRef) && slot.of(false)?.isThis == true))
      throw UnsupportedErr("RDF parent-relative This mapping not supported for ${slot.qname}")
    if (type.isGrid)
      throw UnsupportedErr("RDF Grid mapping not supported for ${slot.qname} of ${type.qname}")
    if (type.qname == "sys::Collection")
      throw UnsupportedErr("RDF Collection mapping not supported for ${slot.qname} of ${type.qname}")
    if (type.isFunc)
      throw UnsupportedErr("RDF Func mapping not supported for ${slot.qname} of ${type.qname}")
    if (type.isInterface)
      throw UnsupportedErr("RDF Interface mapping not supported for ${slot.qname} of ${type.qname}")
    if (type.isComp)
      throw UnsupportedErr("RDF runtime component mapping not supported for ${slot.qname} of ${type.qname}")

    if (slot.isQuery)
    {
      member := slot.slots.list.first
      if (member != null)
        throw UnsupportedErr("RDF query body mapping not supported for member ${member.qname}")
    }

    // A lookup record carries its id in its IRI. A nested Dict carries it on the blank node.
    if (slot.name == "id" && type.isRef)
    {
      min := slot.isMaybe ? "" : "sh:minCount 1 ; "
      w("  sh:or ( [ sh:nodeKind sh:IRI ] [ sh:nodeKind sh:BlankNode ; sh:property [ sh:path xetoRdf:sourceId ; sh:nodeKind sh:IRI ; ${min}sh:maxCount 1 ] ] ) ;").nl
      return
    }

    // build constraints
    sh := Str:Obj[:]
    sh.ordered = true
    fitting := null as Str
    hasMinCount := !slot.isMaybe
    hasMaxCount := true

    // value type
    isQuantityValue := isQuantityValueSlot(slot)
    isLiteral := ((type.isScalar && !type.isRef) || type.qname == "sys::TimeZone") &&
                 !isQuantityValue && type.qname != "sys::Unit" &&
                 type.qname != "sys::UnitQuantity"
    datatype := isLiteral ? scalarDatatype(type) : null
    if (slot.isQuery)
    {
      // `of` filters query results; it is not a constraint on every reached record.
      hasMinCount = false
      hasMaxCount = false
    }
    else if (type.qname == "sys::Unit")
    {
      sh["class"] = "qudt:Unit"
    }
    else if (isQuantityValue)
    {
      // The scalar's datatype and range move to qudt:numericValue below.
    }
    else if (isLiteral)
    {
      sh["datatype"] = datatype
    }
    else if (type.isRef || type.isMultiRef)
    {
      of := slot.of(false)?.qname
      sh["nodeKind"] = "sh:IRI"
      // A stored spec Ref names a schema type, not a runtime Entity.
      if (slot.name == "spec" && (of == null || of == "sys::Spec"))
        sh["class"] = "rdfs:Class"
      else
        sh["class"] = of == null ? "xetoRdf:Record" : qnameToUri(of)
      if (of == "sys::Dict")
      {
        sh.remove("class")
        fitting = dictFitting()
      }
      else if (of != null && slot.of.isSugar)
      {
        sh.remove("class")
        fitting = RdfQueryCompiler(ns, curLib).fittingShape(slot.of)
      }
      else if (of != null)
      {
        libraries := ns.libs.dup
        if (!libraries.contains(curLib)) libraries.add(curLib)
        target := slot.of
        members := RdfQueryCompiler.recordDefinitions(libraries).findAll |candidate|
          { candidate.parent?.isQuery == true && candidate.fits(target) &&
            !RdfQueryCompiler.hasNominalClassPath(candidate, target) }
        if (!members.isEmpty)
        {
          alternatives := members.map |member->Str| { qnameToUri(member.qname) }.unique.sort
          alternatives.remove(sh["class"])
          alternatives.insert(0, sh.remove("class"))
          sh["or"] = "( " + alternatives.map |uri->Str| { "[ sh:class $uri ]" }.join(" ") + " )"
        }
      }
      if (type.isMultiRef) hasMaxCount = false
    }
    else if (type.isEnum)
    {
      if (type.qname == "sys::UnitQuantity") sh["node"] = nodeShapeRef("sys::UnitQuantityShape")
      else sh["datatype"] = "xsd:string"
    }
    else if (type.isChoice)
    {
      choice := ns.choice(slot)
      hasMinCount = !choice.isMaybe
      hasMaxCount = !choice.isMultiChoice
    }
    else if (type.isList)
    {
      // List item and size constraints are emitted below on the RDF
      // collection path. The outer slot remains one list value.
    }
    else if (type.isDict)
    {
      sh["node"] = nodeShapeRef(type.qname)
      sh["nodeKind"] = "sh:BlankNode"
      fitting = inlineFitting(type)
    }
    else if (type.qname == "sys::Obj")
    {
      // Obj deliberately constrains only cardinality.
    }
    else
    {
      throw UnsupportedErr("RDF slot type mapping not supported for ${slot.qname} of ${type.qname}")
    }

    // A reusable field shape accepts each property used to store this tag.
    byTag := fieldConstraintsByTag && slot.name != "spec" && !slot.isQuery
    propertyIris := byTag ? resultFieldProperties(slot.name) : null
    requiredMultiRef := hasMinCount && type.isMultiRef
    path := ""
    Str? aliasList
    if (propertyIris == null) path = qnameToUri(slot.name == "spec" ? "sys::spec" : slot.qname)
    else if (requiredMultiRef && propertyIris.size == 1) path = propertyIris.first
    else
    {
      aliasList = requiredMultiRef && propertyIris.size > 1 ? sharedMultiRefList(propertyIris) :
        "( " + propertyIris.join(" ") + " )"
      path = "[ sh:alternativePath $aliasList ]"
    }

    // An explicitly empty MultiRef satisfies presence without any target links.
    if (requiredMultiRef)
    {
      emptyCheck := aliasList == null ? "sh:hasValue $path" :
        "sh:qualifiedValueShape [ sh:in $aliasList ] ; sh:qualifiedMinCount 1"
      w("  sh:node [ sh:or ( [ sh:property [ sh:path $path ; sh:minCount 1 ] ] [ sh:property [ sh:path xetoRdf:emptyMultiRef ; $emptyCheck ] ] ) ] ;").nl
    }
    else if (hasMinCount) sh["minCount"] = "1"
    if (hasMaxCount) sh["maxCount"] = "1"

    // write property shape
    w("  sh:property [").nl
    w("    sh:path ")
    if (slot.isQuery) queryPath(slot)
    else w(path)
    w(" ;").nl
    sh.each |v, n| { w("    sh:").w(n).w(" ").w(v).w(" ;").nl }
    if ((type.isRef || type.isMultiRef) && slot.name != "spec" && slot.of(false) != null)
      w("    sh:class xetoRdf:Record ;").nl
    if (fitting != null) w("    ").w(fitting).w(" ;").nl
    if (type.isEnum && type.qname != "sys::Unit" &&
        type.qname != "sys::TimeZone")
      enumConstraint(type)
    if (type.qname == "sys::UnitQuantity" && slot.meta.has("invariant"))
    {
      key := slot.meta["val"]?.toStr ?: throw UnsupportedErr("Missing invariant UnitQuantity value for ${slot.qname}")
      if (type.enum.spec(key, false) == null) throw UnsupportedErr("Invalid UnitQuantity value: $key")
      w("    sh:hasValue ").qname("sys::UnitQuantity.$key").w(" ;").nl
    }
    if (type.isChoice) choiceConstraint(slot)
    if (type.isList) listConstraint(slot)
    if (type.qname == "sys::Unit")
    {
      quantity := metaQuantity(slot)
      if (quantity != null) quantityKindConstraint(quantity, "    ")
    }
    if (isQuantityValue) quantityValueConstraint(slot)
    if (datatype != null) scalarConstraints(slot, datatype)
    w("  ] ;").nl
  }

  ** Write the computed SHACL property path for a query slot. Query metadata
  ** is resolved in the library that owns the declaration, which matters for
  ** slots contributed to another library's type by a mixin.
  private Void queryPath(Spec query)
  {
    viaVal := query.meta["via"]
    inverseVal := query.meta["inverse"]
    if (viaVal != null && inverseVal != null)
      throw UnsupportedErr("RDF query ${query.qname} cannot declare both via and inverse")

    if (viaVal != null)
    {
      via := viaVal as Str
        ?: throw UnsupportedErr("Invalid via metadata for ${query.qname}: ${viaVal.typeof}")
      writeViaPath(query, via, false)
      return
    }

    if (inverseVal != null)
    {
      inverse := inverseVal as Str
        ?: throw UnsupportedErr("Invalid inverse metadata for ${query.qname}: ${inverseVal.typeof}")
      validateQueryPath(query, inverse, false)
      inverseQname := resolveQueryName(query, inverse)
      inverseQuery := resolveSpec(inverseQname)
      if (inverseQuery != null && inverseQuery.isQuery)
      {
        inverseViaVal := inverseQuery.meta["via"]
        inverseVia := inverseViaVal as Str
        if (inverseViaVal != null && inverseVia == null)
          throw UnsupportedErr("Invalid via metadata for ${inverseQuery.qname}: ${inverseViaVal.typeof}")
        if (inverseVia == null)
          throw UnsupportedErr("Inverse query ${query.qname} must reference a via query: ${inverseQname}")
        writeViaPath(inverseQuery, inverseVia, true)
      }
      else
      {
        w("[ sh:inversePath ").qname(inverseQname).w(" ]")
      }
      return
    }

    // A plain query is still computed and has no cardinality, but its RDF
    // predicate is the ordinary declared slot property.
    qname(query.qname)
  }

  private Void writeViaPath(Spec query, Str source, Bool inverse)
  {
    validateQueryPath(query, source, true)

    quantifier := ""
    if (source.endsWith("+") || source.endsWith("*"))
    {
      quantifier = source[-1].toChar
      source = source[0..-2]
    }

    property := source == "spec" ? "sys::spec" : resolveQueryName(query, source)
    if (!quantifier.isEmpty)
      w(quantifier == "+" ? "[ sh:oneOrMorePath " : "[ sh:zeroOrMorePath ")
    if (inverse) w("[ sh:inversePath ")
    qname(property)
    if (inverse) w(" ]")
    if (!quantifier.isEmpty) w(" ]")
  }

  private Void validateQueryPath(Spec query, Str source, Bool allowQuantifier)
  {
    if (source.isEmpty)
      throw UnsupportedErr("Empty query path for ${query.qname}")

    path := source
    if (allowQuantifier && (path.endsWith("+") || path.endsWith("*")))
    {
      path = path[0..-2]
      if (path.isEmpty)
        throw UnsupportedErr("Empty query path for ${query.qname}")
    }

    if (path.contains("+") || path.contains("*") || !queryPathRef.matches(path))
      throw UnsupportedErr("Invalid query path for ${query.qname}: ${source}")
  }

  ** Resolve an unqualified path relative to the query declaration. A
  ** Spec.slot path is relative to the declaration's library; a fully
  ** qualified lib::Spec.slot path retains its explicit owner.
  private Str resolveQueryName(Spec query, Str name)
  {
    if (name.contains("::")) return name
    if (name.contains(".")) return "${query.lib.name}::${name}"
    parent := query.parent
      ?: throw UnsupportedErr("Query ${query.qname} has no declaring parent")
    return "${parent.qname}.${name}"
  }

  ** Namespace lookup does not include a temporary library until installed,
  ** so fall back to the currently exported library for its own query slots.
  private Spec? resolveSpec(Str qname)
  {
    found := ns.spec(qname, false)
    if (found != null) return found

    lib := curLib
    if (lib == null || !qname.startsWith("${lib.name}::")) return null
    local := qname[qname.index("::") + 2..-1]
    dot := local.index(".")
    if (dot == null) return lib.spec(local, false)
    parent := lib.spec(local[0..<dot], false)
    if (parent == null) return null
    return parent.slot(local[dot + 1..-1], false)
  }

  ** Unit constraints on a Number can come from its bounds or fixed value.
  private Unit[] requiredNumberUnits(Spec slot)
  {
    units := Unit[,]
    units.addNotNull(metaUnit(slot))
    units.addNotNull((slot.meta["minVal"] as Number)?.unit)
    units.addNotNull((slot.meta["maxVal"] as Number)?.unit)
    if (slot.meta.has("invariant")) units.addNotNull((slot.meta["val"] as Number)?.unit)
    return units.unique
  }

  private Bool isQuantityValueSlot(Spec slot)
  {
    slot.type.qname == "sys::Number" &&
      (!requiredNumberUnits(slot).isEmpty || metaQuantity(slot) != null ||
       (slot.meta.missing("unitless") && slot.meta.missing("invariant")))
  }

  private Void quantityValueConstraint(Spec slot)
  {
    units := requiredNumberUnits(slot)
    allowsLiteral := units.isEmpty && metaQuantity(slot) == null
    if (units.size > 1 || slot.meta.has("unitless") ||
        (slot.meta.has("invariant") && (slot.meta["val"] as Number)?.unit == null))
    {
      w("    sh:in () ;").nl
      return
    }
    if (allowsLiteral)
    {
      w("    sh:or ( [ sh:datatype xsd:double ;").nl
      scalarConstraints(slot, "xsd:double")
      w("    ] [").nl
    }
    else w("    sh:node [").nl
    w("      sh:class qudt:QuantityValue ;").nl
    if (units.isEmpty)
    {
      needsUnitNames = true
      w("      sh:node xetoRdf:QuantityUnitNameShape ;").nl
    }
    else if (qudt.ambiguousUnitNames.containsKey(qudt.unit(units.first)))
      w("      sh:property [ sh:path xetoRdf:unitName ; sh:hasValue ").literal(units.first.name).w("^^xsd:string ; sh:maxCount 1 ] ;").nl
    quantity := metaQuantity(slot)
    quantityUnits := quantity == null ? null : qudt.unitsByQuantity.get(quantity, Str:Str[:])
    if (quantityUnits != null)
    {
      names := quantityUnits.findAll |iri| { qudt.ambiguousUnitNames.containsKey(iri) }.keys.sort
      if (!names.isEmpty)
      {
        w("      sh:property [ sh:path xetoRdf:unitName ; sh:in ( ")
        names.each |name| { literal(name).w("^^xsd:string ") }
        w(") ] ;").nl
      }
    }
    w("      sh:property [").nl
    w("        sh:path qudt:numericValue ;").nl
    w("        sh:datatype xsd:double ;").nl

    minVal := quantityNumericMeta(slot, "minVal")
    if (minVal != null) w("        sh:minInclusive ").literal(minVal).w("^^xsd:double ;").nl
    maxVal := quantityNumericMeta(slot, "maxVal")
    if (maxVal != null) w("        sh:maxInclusive ").literal(maxVal).w("^^xsd:double ;").nl
    if (slot.meta.has("invariant"))
    {
      val := quantityNumericMeta(slot, "val", false)
      if (val == null)
        throw UnsupportedErr("Invariant quantity slot ${slot.qname} is missing val metadata")
      w("        sh:hasValue ").literal(val).w("^^xsd:double ;").nl
    }
    w("        sh:minCount 1 ;").nl
    w("        sh:maxCount 1 ;").nl
    w("      ] ;").nl

    w("      sh:property [").nl
    w("        sh:path qudt:unit ;").nl
    w("        sh:class qudt:Unit ;").nl
    if (!units.isEmpty)
      w("        sh:hasValue ").w(qudt.unit(units.first)).w(" ;").nl
    if (quantity != null)
    {
      w("        sh:in ( ").w(quantityUnits.vals.unique.sort.join(" ")).w(" ) ;").nl
      quantityKindConstraint(quantity, "        ")
    }
    w("        sh:minCount 1 ;").nl
    w("        sh:maxCount 1 ;").nl
    w("      ]").nl
    w(allowsLiteral ? "    ] ) ;" : "    ] ;").nl
  }

  private Void writeUnitNameShape()
  {
    if (!needsUnitNames) return
    groups := qudt.ambiguousUnitNames
    iris := groups.keys.sort
    w("xetoRdf:QuantityUnitNameShape a sh:NodeShape ; sh:or (").nl
    w("  [ sh:not [ sh:property [ sh:path qudt:unit ; sh:in ( ").w(iris.join(" ")).w(" ) ] ] ]").nl
    iris.each |iri|
    {
      w("  [ sh:property [ sh:path qudt:unit ; sh:hasValue ").w(iri).w(" ] ; sh:property [ sh:path xetoRdf:unitName ; sh:minCount 1 ; sh:maxCount 1 ; sh:in ( ")
      groups[iri].each |name| { literal(name).w("^^xsd:string ") }
      w(") ] ]").nl
    }
    w(") .").nl
  }

  private Void quantityKindConstraint(UnitQuantity quantity, Str indent)
  {
    targets := qudt.quantity(quantity)
    if (targets.size == 1)
    {
      w(indent).w("sh:node [ sh:property [ sh:path ( qudt:hasQuantityKind [ sh:zeroOrMorePath skos:broader ] ) ; sh:hasValue quantitykind:").w(targets.first).w(" ] ] ;").nl
      return
    }

    w(indent).w("sh:node [ sh:or (").nl
    targets.each |target|
    {
      w(indent).w("  [ sh:property [ sh:path ( qudt:hasQuantityKind [ sh:zeroOrMorePath skos:broader ] ) ; sh:hasValue quantitykind:").w(target).w(" ] ]").nl
    }
    w(indent).w(") ] ;").nl
  }

  private Unit? metaUnit(Spec slot)
  {
    val := slot.meta["unit"]
    if (val == null) return null
    unit := val as Unit
    if (unit != null) return unit
    if (val is Str) return Unit.fromStr(val)
    throw UnsupportedErr("Invalid unit metadata for ${slot.qname}: ${val.typeof}")
  }

  private UnitQuantity? metaQuantity(Spec slot)
  {
    val := slot.meta["quantity"]
    if (val == null) return null
    quantity := val as UnitQuantity
    if (quantity != null) return quantity
    if (val is Str) return UnitQuantity.fromStr(val)
    throw UnsupportedErr("Invalid quantity metadata for ${slot.qname}: ${val.typeof}")
  }

  private Void choiceConstraint(Spec slot)
  {
    // The RDF specification constrains a choice slot to the member IRIs
    // visible in the active namespace, rather than to marker values.
    members := choiceMembers(slot)
    if (members.isEmpty)
      throw UnsupportedErr("RDF choice ${slot.qname} has no members in the active namespace")
    w("    sh:in (")
    members.each |member, i|
    {
      if (i > 0) w(" ")
      qname(member.qname)
    }
    w(") ;").nl
  }

  private Spec[] choiceMembers(Spec slot)
  {
    // The declared slot type defines the selected branch. For an intermediate
    // Choice this includes the marker-bearing type itself and its descendants,
    // but excludes sibling branches under the root Choice.
    choiceType := slot.type

    // Namespace types cover installed dependency libraries. curLib is merged
    // explicitly because temporary or currently-exported libraries are not
    // necessarily installed in Namespace.eachType yet. Key by qname so a
    // library visible through both paths contributes each candidate once.
    candidates := Str:Spec[:]
    ns.eachType |candidate| { candidates[candidate.qname] = candidate }
    curLib?.types?.each |candidate| { candidates[candidate.qname] = candidate }

    members := Spec[,]
    candidates.each |candidate|
    {
      if (!candidate.isChoice) return
      if (!candidate.isa(choiceType)) return
      if (!candidate.slots.list.any |Spec memberSlot->Bool| { memberSlot.isMarker }) return
      members.add(candidate)
    }
    members.sort |a, b| { a.qname <=> b.qname }
    return members
  }

  private Void listConstraint(Spec slot)
  {
    of := slot.of(false)
    validateListItemType(slot, of)

    minSize := intMeta(slot, "minSize")
    if (slot.meta.has("nonEmpty") && (minSize == null || minSize < 1)) minSize = 1
    maxSize := intMeta(slot, "maxSize")

    // A Xeto list is one slot value represented by an RDF collection. Validate
    // item values through rdf:first, but count rdf:rest nodes for size so equal
    // item values do not collapse under SHACL property-path set semantics.
    w("    sh:node [").nl
    if (of != null)
    {
      w("      sh:property [").nl
      w("        sh:path ( [ sh:zeroOrMorePath rdf:rest ] rdf:first ) ;").nl
      if (of.isMarker)
        w("        sh:in ( xetoRdf:markerValue ) ;").nl
      else if (of.isScalar)
      {
        w("        sh:datatype ").w(scalarDatatype(of)).w(" ;").nl
        if (isCustomScalar(of))
        {
          patterns := scalarPatterns(of, scalarDatatype(of))
          if (!patterns.isEmpty)
          {
            w("        sh:and (").nl
            patterns.each |pattern| { w("          [ sh:pattern ").literal(pattern).w(" ]").nl }
            w("        ) ;").nl
          }
        }
      }
      else if (of.isDict)
      {
        w("        ").w(inlineFitting(of)).w(" ;").nl
        w("        sh:nodeKind sh:BlankNode ;").nl
        w("        sh:node ").w(nodeShapeRef(of.qname)).w(" ;").nl
      }
      w("      ] ;").nl
    }
    w("      sh:property [").nl
    w("        sh:path [ sh:zeroOrMorePath rdf:rest ] ;").nl
    w("        sh:hasValue rdf:nil ;").nl
    w("        sh:or (").nl
    w("          [ sh:in ( rdf:nil ) ;").nl
    w("            sh:property [ sh:path rdf:first ; sh:maxCount 0 ], [ sh:path rdf:rest ; sh:maxCount 0 ] ]").nl
    w("          [ sh:not [ sh:in ( rdf:nil ) ] ;").nl
    w("            sh:property [ sh:path rdf:first ; sh:minCount 1 ; sh:maxCount 1 ],").nl
    w("                        [ sh:path rdf:rest ; sh:minCount 1 ; sh:maxCount 1 ] ]").nl
    w("        ) ;").nl
    if (minSize != null) w("        sh:minCount ").w(listNodeCount(slot, "minSize", minSize)).w(" ;").nl
    if (maxSize != null) w("        sh:maxCount ").w(listNodeCount(slot, "maxSize", maxSize)).w(" ;").nl
    w("      ] ;").nl
    w("    ] ;").nl
  }

  private Int listNodeCount(Spec slot, Str name, Int size)
  {
    if (size == Int.maxVal)
      throw UnsupportedErr("${name} is too large for RDF list-node counting on ${slot.qname}")
    return size + 1
  }

  private Str inlineFitting(Spec type)
  {
    predicate := "sh:class " + qnameToUri(type.qname)
    if (type.qname == "sys::Dict") predicate = dictFitting()
    else if (type.isSugar) predicate = RdfQueryCompiler(ns, curLib).fittingShape(type)
    return "sh:or ( [ sh:property [ sh:path sys:spec ; sh:maxCount 0 ] ] [ $predicate ] )"
  }

  private Str dictFitting()
  {
    predicate := "sh:class " + qnameToUri("sys::Dict")
    libs := ns.libs.dup
    if (!libs.contains(curLib)) libs.add(curLib)
    unions := RdfQueryCompiler.recordDefinitions(libs)
      .findAll |s| { s.base?.qname == "sys::Or" && RdfQueryResultShaclShapes.isRecordType(s) }
      .sort |a, b| { a.qname <=> b.qname }
    if (unions.isEmpty) return predicate
    branches := unions.map |s->Str| { "[ sh:class " + qnameToUri(s.qname) + " ]" }
    return "sh:or ( [ $predicate ] " + branches.join(" ") + " )"
  }

  private Void validateListItemType(Spec slot, Spec? of)
  {
    if (of == null || of.isMarker) return

    // The current public mapping defines scalar and direct-dictionary items.
    // Deferred forms fail closed instead of being omitted or stringified.
    kind := "item type ${of.qname}"
    if (of.isChoice) kind = "choice item type ${of.qname}"
    else if (of.qname == "sys::Unit") kind = "unit item type ${of.qname}"
    else if (of.isEnum) kind = "enum item type ${of.qname}"
    else if (of.isRef || of.isMultiRef) kind = "reference item type ${of.qname}"
    else if (of.isList) kind = "nested-list item type ${of.qname}"
    else if (of.isScalar)
    {
      scalarDatatype(of)
      return
    }
    else if (of.isDict) return
    throw UnsupportedErr("RDF list mapping not supported for ${slot.qname}: ${kind}")
  }

  private Void enumConstraint(Spec type)
  {
    if (type.qname == "sys::UnitQuantity")
    {
      type.enum.keys.each |key| { quantityKeys[key] = true }
      return
    }
    w("    sh:in (")
    type.enum.keys.sort.each |key, i|
    {
      if (i > 0) w(" ")
      literal(key).w("^^xsd:string")
    }
    w(") ;").nl
  }

  private Void scalarConstraints(Spec slot, Str datatype)
  {
    meta := slot.meta

    minVal := numericMeta(slot, "minVal", datatype)
    if (minVal != null)
    {
      w("    sh:minInclusive ")
      if (datatype == "xsd:double") literal(minVal).w("^^xsd:double")
      else w(minVal)
      w(" ;").nl
    }

    maxVal := numericMeta(slot, "maxVal", datatype)
    if (maxVal != null)
    {
      w("    sh:maxInclusive ")
      if (datatype == "xsd:double") literal(maxVal).w("^^xsd:double")
      else w(maxVal)
      w(" ;").nl
    }

    minSize := intMeta(slot, "minSize")
    if (minSize != null) w("    sh:minLength ").w(minSize).w(" ;").nl

    maxSize := intMeta(slot, "maxSize")
    if (maxSize != null) w("    sh:maxLength ").w(maxSize).w(" ;").nl

    patterns := scalarPatterns(slot, datatype)
    if (meta.has("nonEmpty") && !patterns.contains("\\S")) patterns.add("\\S")
    patterns.sort
    if (patterns.size > 1) w("    sh:and (").nl
    patterns.each |pattern|
    {
      if (patterns.size > 1) w("      [ sh:pattern ").literal(pattern).w(" ]").nl
      else w("    sh:pattern ").literal(pattern).w(" ;").nl
    }
    if (patterns.size > 1) w("    ) ;").nl

    if (meta.has("invariant"))
    {
      val := meta["val"]
      if (val == null)
        throw UnsupportedErr("Invariant scalar slot ${slot.qname} is missing val metadata")
      w("    sh:hasValue ")
      typedLiteral(val, slot.type, slot.qname)
      w(" ;").nl
    }
  }

  private Str scalarDatatype(Spec type)
  {
    switch (type.qname)
    {
      case "sys::Str":      return "xsd:string"
      case "sys::Number":   return "xsd:double"
      case "sys::Float":    return "xsd:double"
      case "sys::Int":      return "xsd:integer"
      case "sys::Bool":     return "xsd:boolean"
      case "sys::Date":     return "xsd:date"
      case "sys::Time":     return "xsd:time"
      case "sys::DateTime": return "xsd:dateTime"
      case "sys::Uri":      return "xsd:anyURI"
      case "sys::TimeZone": return "xsd:string"
    }

    if (type.isEnum && type.qname != "sys::Unit" && type.qname != "sys::UnitQuantity")
      return "xsd:string"
    if (isCustomScalar(type)) return qnameToUri(type.qname)
    throw UnsupportedErr("RDF scalar datatype not supported: ${type.qname}")
  }

  private Bool isCustomScalar(Spec type)
  {
    type.isScalar && !type.isEnum && !type.isRef && !type.isMarker &&
      type.qname != "sys::Scalar" && !isBuiltInScalar(type.qname)
  }

  ** Return every string pattern contributed by the custom scalar hierarchy,
  ** followed by any slot-level refinement. Each pattern is a separate SHACL
  ** constraint, so a value must satisfy the complete inherited contract.
  private Str[] scalarPatterns(Spec slot, Str datatype)
  {
    // Xeto's built-in numeric/date patterns describe source syntax and are
    // not SHACL regex constraints on RDF typed literals.
    if (datatype != "xsd:string" && !isCustomScalar(slot.type)) return Str[,]

    patterns := Str[,]
    added := Str:Bool[:]
    chain := Spec[,]
    seen := Str:Bool[:]
    Spec? cur := slot.type
    while (cur != null && isCustomScalar(cur))
    {
      if (seen.containsKey(cur.qname))
        throw UnsupportedErr("Cyclic Xeto type inheritance while resolving ${slot.type.qname}: ${cur.qname}")
      seen[cur.qname] = true
      chain.add(cur)
      cur = cur.base
    }
    chain.reverse.each |type|
    {
      if (cur == null || type.meta["pattern"] != cur.meta["pattern"])
        addScalarPattern(patterns, added, type.qname, type.meta["pattern"])
    }

    patternVal := slot.meta["pattern"]
    if (patternVal == null) return patterns.sort
    if (cur != null && patternVal == cur.meta["pattern"]) return patterns.sort
    pattern := patternVal as Str
      ?: throw UnsupportedErr("Invalid pattern metadata for ${slot.qname}: ${patternVal.typeof}")

    // Built-in scalar patterns describe Xeto's source encoding; they are not
    // additional value constraints. Keep a slot override or a custom scalar's
    // effective pattern.
    type := slot.type
    if (isBuiltInScalar(type.qname))
    {
      typePatternVal := type.meta["pattern"]
      typePattern := typePatternVal as Str
      if (typePatternVal != null && typePattern == null)
        throw UnsupportedErr("Invalid pattern metadata for ${type.qname}: ${typePatternVal.typeof}")
      if (pattern == typePattern) return patterns.sort
    }
    if (!added.containsKey(pattern))
    {
      added[pattern] = true
      patterns.add(pattern)
    }
    return patterns.sort
  }

  private Void addScalarPattern(Str[] patterns, Str:Bool added, Str owner, Obj? val)
  {
    if (val == null) return
    pattern := val as Str
      ?: throw UnsupportedErr("Invalid pattern metadata for ${owner}: ${val.typeof}")
    if (added.containsKey(pattern)) return
    added[pattern] = true
    patterns.add(pattern)
  }

  private Bool isBuiltInScalar(Str qname)
  {
    qname == "sys::Str"     || qname == "sys::Number" ||
    qname == "sys::Float"   || qname == "sys::Int"    ||
    qname == "sys::Bool"    ||
    qname == "sys::Date"    || qname == "sys::Time"   ||
    qname == "sys::DateTime"|| qname == "sys::Uri"    ||
    qname == "sys::TimeZone"
  }

  private Str? numericMeta(Spec slot, Str name, Str datatype)
  {
    val := slot.meta[name]
    if (val == null) return null
    context := "${slot.qname}.${name}"
    if (datatype == "xsd:double")
    {
      if (val is Int) return doubleLexical(val.toStr, context)
      if (val is Float)
      {
        lexical := doubleLexical(val.toStr, context)
        if (lexical == "NaN")
          throw UnsupportedErr("Invalid numeric metadata for ${context}: NaN is not an ordered bound")
        return lexical
      }
      num := val as Number
      if (num == null || num.unit != null)
        throw UnsupportedErr("Invalid numeric metadata for ${context}: ${val.typeof}")
      lexical := doubleLexical(num.toFloat.toStr, context)
      if (lexical == "NaN")
        throw UnsupportedErr("Invalid numeric metadata for ${context}: NaN is not an ordered bound")
      return lexical
    }
    if (datatype == "xsd:integer") return intMeta(slot, name)?.toStr
    throw UnsupportedErr("Invalid numeric metadata datatype for ${context}: ${datatype}")
  }

  private Str? quantityNumericMeta(Spec slot, Str name, Bool ordered := true)
  {
    val := slot.meta[name]
    if (val == null) return null
    context := "${slot.qname}.${name}"
    if (val is Int) return doubleLexical(val.toStr, context)
    if (val is Float)
    {
      lexical := doubleLexical(val.toStr, context)
      if (ordered && lexical == "NaN")
        throw UnsupportedErr("Invalid numeric metadata for ${context}: NaN is not an ordered bound")
      return lexical
    }
    num := val as Number
    if (num == null)
      throw UnsupportedErr("Invalid numeric metadata for ${slot.qname}.${name}: ${val.typeof}")
    lexical := doubleLexical(num.toFloat.toStr, context)
    if (ordered && lexical == "NaN")
      throw UnsupportedErr("Invalid numeric metadata for ${context}: NaN is not an ordered bound")
    return lexical
  }

  private Int? intMeta(Spec slot, Str name)
  {
    val := slot.meta[name]
    if (val == null) return null
    if (val is Int) return val
    num := val as Number
    if (num == null)
      throw UnsupportedErr("Invalid integer metadata for ${slot.qname}.${name}: ${val.typeof}")
    if (num.unit != null)
      throw UnsupportedErr("Invalid integer metadata for ${slot.qname}.${name}: unit-bearing Number")
    if (!num.isInt)
      throw UnsupportedErr("Invalid integer metadata for ${slot.qname}.${name}: non-integer Number")
    return num.toInt
  }

  ** Convert only runtime values with a defined scalar mapping. This avoids
  ** accepting an arbitrary object merely because its `toStr` happens to look
  ** like a legal lexical form for the requested RDF datatype.
  private This typedLiteral(Obj val, Spec type, Str context)
  {
    datatype := scalarDatatype(type)
    lexical := scalarLexical(val, type, context)
    return literal(lexical).w("^^").w(datatype)
  }

  private Str scalarLexical(Obj val, Spec type, Str context)
  {
    qname := type.qname
    wrapped := val as Scalar
    if (wrapped != null)
    {
      if (wrapped.qname != qname && resolveSpec(wrapped.qname)?.isa(type) != true)
        throw UnsupportedErr("Expected ${qname} for ${context}, not ${wrapped.qname}")
      val = wrapped.val
    }

    if (qname == "sys::Str")
      return val as Str ?: throw UnsupportedErr("Expected Str for ${context}, not ${val.typeof}")

    if (isCustomScalar(type) || (type.isEnum && qname != "sys::Unit" && qname != "sys::UnitQuantity"))
    {
      str := val as Str
      if (str != null) return str
      binding := type.binding
      if (binding.isScalar && val.typeof.fits(binding.type))
        return binding.encodeScalar(val)
      throw UnsupportedErr("Expected ${binding.type} for ${context}, not ${val.typeof}")
    }

    if (qname == "sys::Int")
    {
      if (val is Int) return val.toStr
      num := val as Number
      if (num == null || num.unit != null || num.isSpecial || !num.isInt)
        throw UnsupportedErr("Expected integer value for ${context}, not ${val.typeof}")
      return num.toInt.toStr
    }

    if (qname == "sys::Number")
    {
      if (val is Int) return doubleLexical(val.toStr, context)
      num := val as Number
      if (num == null || num.unit != null)
        throw UnsupportedErr("Expected unitless Number for ${context}, not ${val.typeof}")
      return doubleLexical(num.toFloat.toStr, context)
    }

    if (qname == "sys::Float")
    {
      if (val is Int) return doubleLexical(val.toStr, context)
      float := val as Float
      if (float != null) return doubleLexical(float.toStr, context)
      num := val as Number
      if (num == null || num.unit != null)
        throw UnsupportedErr("Expected unitless Float for ${context}, not ${val.typeof}")
      return doubleLexical(num.toFloat.toStr, context)
    }

    if (qname == "sys::Bool")
    {
      if (val is Bool) return val.toStr
      str := val as Str
      if (str == "true" || str == "false") return str
      throw UnsupportedErr("Expected Bool for ${context}, not ${val.typeof}")
    }

    if (qname == "sys::Date")
    {
      if (val is Date) return val.toStr
      str := val as Str
      if (str != null && Date.fromStr(str, false) != null) return str
      throw UnsupportedErr("Expected Date for ${context}, not ${val.typeof}")
    }

    if (qname == "sys::Time")
    {
      if (val is Time) return val.toStr
      str := val as Str
      if (str != null && Time.fromStr(str, false) != null) return str
      throw UnsupportedErr("Expected Time for ${context}, not ${val.typeof}")
    }

    if (qname == "sys::DateTime")
    {
      if (val is DateTime) return ((DateTime)val).toIso
      str := val as Str
      if (str != null && DateTime.fromStr(str, false) != null) return str
      throw UnsupportedErr("Expected DateTime for ${context}, not ${val.typeof}")
    }

    if (qname == "sys::Uri")
    {
      if (val is Uri) return val.toStr
      str := val as Str
      if (str != null && Uri.fromStr(str, false) != null) return str
      throw UnsupportedErr("Expected Uri for ${context}, not ${val.typeof}")
    }

    if (qname == "sys::TimeZone")
    {
      if (val is TimeZone) return val.toStr
      str := val as Str
      if (str != null && TimeZone.fromStr(str, false) != null) return str
      throw UnsupportedErr("Expected TimeZone for ${context}, not ${val.typeof}")
    }

    throw UnsupportedErr("RDF scalar value mapping not supported for ${context} of ${qname}")
  }

  private This global(Spec x)
  {
    return prop(x)
  }

  private This slot(Spec x)
  {
    prop(x)
  }

  private This prop(Spec x)
  {
    if (x.isMarker) return propMarker(x)
    return propVal(x)
  }

  private This propMarker(Spec x)
  {
    qname(x.qname).nl
    w("  a sys:Marker ;").nl
    if (x.base != null && !x.base.isType)
      w("  rdfs:subPropertyOf ").qname(x.base.qname).w(" ;").nl
    labelAndDoc(x)
    w(".").nl
    return this
  }

  private This propVal(Spec x)
  {
    qname(x.qname).nl
    w("  a rdf:Property ;").nl
    if (x.base != null && !x.base.isType)
      w("  rdfs:subPropertyOf ").qname(x.base.qname).w(" ;").nl
    labelAndDoc(x)
    w(".").nl
    return this
  }

  ** Sealed is a schema validity rule rather than an RDF statement. Xeto's
  ** compiler normally prevents this state, but an exporter must still fail
  ** closed if handed a namespace assembled by another implementation.
  private Void validateSealedNamespace(Lib lib)
  {
    candidates := Str:Spec[:]
    ns.eachType |candidate| { candidates[candidate.qname] = candidate }
    lib.types.each |candidate| { candidates[candidate.qname] = candidate }
    candidates.each |candidate|
    {
      base := candidate.base
      if (base == null) return
      if (base.lib.name != candidate.lib.name && base.meta.has("sealed"))
        throw UnsupportedErr("External subtype ${candidate.qname} extends sealed spec ${base.qname}")
    }
  }

  private This labelAndDoc(Spec x)
  {
    w("  rdfs:label \"").w(x.name).w("\"@en ;").nl
    doc := x.metaOwn.get("doc") as Str
    if (doc != null && !doc.isEmpty)
      w("  rdfs:comment ").literal(doc).w("@en ;").nl
    return this
  }

//////////////////////////////////////////////////////////////////////////
// Instances
//////////////////////////////////////////////////////////////////////////

  ** Export a runtime snapshot using this library's resolved namespace.
  ** The supplied records replace, rather than supplement, library instances.
  This runtimeInstances(Lib lib, Dict[] records)
  {
    seen := Ref:Bool[:]
    records.each |record| {
      if (seen.containsKey(record.id)) throw ArgErr("Duplicate lookup record id: ${record.id}")
      seen[record.id] = true
    }
    prepareLibrary(lib)
    records.each |record| { instance(record) }
    return this
  }

  private Void prepareLibrary(Lib lib)
  {
    // A temporary library can be exported before it belongs to ns.versions.
    if (baseUri != null) checkProjectNamespace(lib.name, lib.version, lib)
    this.curLib = lib
    this.needsUnitNames = false
    this.quantityKeys.clear
    this.instanceMemberSpecs.clear
    this.isSys = lib.name == "sys"
    validateNamespaceVersions(lib)
    prefixDefs(lib)
  }

  override This instance(Dict instance)
  {
    spec := instanceSpec(instance)
    if (!wrotePrefixes) prefixDefs()
    this.id(instance.id).nl
    w("  a xetoRdf:Record, ").qname(spec.qname).w(" ;").nl
    instanceMembers(instance, spec, "  ")
    spec.slots.each |s| { if (s.isChoice) instanceChoice(instance, s) }
    w(".").nl
    // Each aliased slot points to one blank node. Writing its fields can
    // enqueue another aliased slot before this loop finishes.
    for (i := 0; i < pendingInline.size; ++i)
    {
      w("_:inline").w(firstInlineIndex + i).w(" ")
      pendingInline[i].call
      w(".").nl
    }
    firstInlineIndex += pendingInline.size
    pendingInline.clear
    return this
  }

  private Void instanceMembers(Dict instance, Spec spec, Str indent)
  {
    // Preserve the stored value, not an inferred type or ancestor.
    storedSpec := instance["spec"]
    if (storedSpec != null) instanceMember("sys:spec", ns.spec("sys::Obj"), storedSpec, indent)
    storedNames := Str:Bool[:]
    instance.each |val, name| { storedNames[name] = true }

    choiceTags := Str:Bool[:]
    spec.slots.each |slot|
    {
      if (!slot.isChoice) return
      choiceTags[slot.name] = true
      instanceChoiceSelections(instance, slot).each |selection|
      {
        selection.slots.each |marker|
        {
          if (marker.isMarker) choiceTags[marker.name] = true
        }
      }
    }

    // Reflection exposes the computed Choice. Traversal reads the stored tag,
    // even when its name is the Choice slot itself.
    choiceTags.keys.sort.each |name|
    {
      val := instance[name]
      if (val == null) return
      slot := instanceDeclaredSlot(spec, name) ?: spec.member(name, false)
      if (slot?.isChoice == true || (val == Marker.val && (slot == null || !slot.isSlot || slot.isQuery)))
      {
        instanceMember("<" + tagIri(name) + ">", instanceValueSpec(val) ?: ns.sys.obj, val, indent)
        return
      }
      // Reflection removes selection tags even when they hold ordinary slot values.
      if (slot == null) slot = instanceValueSpec(val) ?: ns.sys.obj
      storedField(name, slot, slot.isSlot ? slot.qname : "${spec.qname}.$name", val, indent)
    }
    members := ns.reflect(instance, spec).members.dup
    members.sort |a, b| { instanceProperty(spec, a) <=> instanceProperty(spec, b) }
    members.each |member|
    {
      if (member.name == "id" || member.name == "spec" || member.isChoice || choiceTags.containsKey(member.name)) return

      slot := instanceDeclaredSlot(spec, member.name) ?: member.spec
      val := storedNames.containsKey(member.name) ? member.val : null
      if (val == null) return

      // The runtime Ref type uses @x as an internal construction placeholder.
      // Only export it when the instance actually authored that member.
      ref := val as Ref
      if (ref != null && ref.id == "x" && !storedNames.containsKey(member.name)) return

      storedField(member.name, slot, instanceProperty(spec, member), val, indent)
    }
  }

  private Void storedField(Str name, Spec slot, Str propertyId, Obj val, Str indent)
  {
    // Slots and globals both wrap their value type. Parameterized list
    // metadata such as `of` and size constraints remains on that wrapper.
    isMember := slot.isSlot || slot.isGlobal
    type := isMember && slot.type.isList ? slot : (isMember ? slot.type : slot)
    if (type.qname == "sys::Obj") type = instanceValueSpec(val) ?: type
    properties := instanceProperties(slot, propertyId).map |p->Str| { qnameToUri(p) }
    properties.add("<" + tagIri(name) + ">")
    if (properties.size > 1 && type.isList && val is List && !((List)val).isEmpty)
    {
      items := (List)val
      of := type.of(false)
      validateListItemType(type, of)
      sharedInline(properties, indent) |->Void|
      {
        w("rdf:first ")
        instanceListItem(properties.first, of, items.first, "")
        w(" ; rdf:rest ( ")
        items.eachRange(1..-1) |item| { instanceListItem(properties.first, of, item, ""); w(" ") }
        w(") ")
      }
      return
    }
    if (properties.size > 1 && val is Dict && (type.isDict || type.qname == "sys::Obj") && !type.isMultiRef)
    {
      sharedInline(properties, indent) |->Void| { inlineMembers(val, type, "") }
      return
    }
    num := val as Number
    if (properties.size > 1 && type.qname == "sys::Number" && num?.unit != null)
    {
      sharedInline(properties, indent) |->Void| { quantityMembers(properties.first, num, "") }
      return
    }
    properties.each |property|
    {
      instanceMember(property, type, val, indent)
    }
  }

  ** Write one value node per stored occurrence and link every slot alias to it.
  private Void sharedInline(Str[] properties, Str indent, |->Void| members)
  {
    node := "_:inline" + (firstInlineIndex + pendingInline.size)
    pendingInline.add(members)
    properties.each |p| { w(indent).w(p).w(" ").w(node).w(" ;").nl }
  }

  internal static Str[] instanceProperties(Spec spec, Str property)
  {
    properties := Str:Bool[:]
    properties[property] = true
    // Globals supply inherited constraints, not extra instance properties.
    while (spec.isSlot && spec.base != null && spec.base.isSlot && !spec.base.isGlobal)
    {
      spec = spec.base
      properties[spec.qname] = true
    }
    return properties.keys.sort
  }

  ** Resolve a runtime tag using the same contributor and global identities as
  ** instance export. Reusable field validation checks these properties.
  internal static Str[] instancePropertiesForTag(Spec parent, Str tag, Lib[] libraries)
  {
    slot := instanceSlot(parent, tag, libraries)
    property := slot != null && slot.isSlot ? slot.qname : "${parent.qname}.$tag"
    return slot == null ? [property] : instanceProperties(slot, property)
  }

  private Str instanceProperty(Spec parent, ReflectMember member)
  {
    spec := instanceDeclaredSlot(parent, member.name) ?: member.spec
    return spec.isSlot ? spec.qname : "${parent.qname}.${member.name}"
  }

  ** Reflection exposes a mixin slot as the target library's materialized
  ** effective slot. Recover this exporting library's declaration so instance
  ** properties retain the contributor qname and its original type contract.
  private Spec? instanceDeclaredSlot(Spec parent, Str name)
  {
    cacheKey := "${parent.qname}.$name"
    if (instanceMemberSpecs.containsKey(cacheKey)) return instanceMemberSpecs[cacheKey]

    // Include installed namespace libraries for direct instance() export, then
    // overlay curLib because a temporary library is not necessarily installed.
    libs := Str:Lib[:]
    ns.libs.each |lib| { libs[lib.name] = lib }
    if (curLib != null) libs[curLib.name] = curLib

    resolved := instanceSlot(parent, name, libs.vals)
    instanceMemberSpecs[cacheKey] = resolved
    return resolved
  }

  ** Recover active mixin declarations before falling back to effective slots.
  @NoDoc static Spec? instanceSlot(Spec parent, Str tag, Lib[] libraries)
  {
    matches := Str:Spec[:]
    libraries.each |lib|
    {
      lib.mixins.each |contribution|
      {
        target := contribution.base
        if (target == null)
          throw UnsupportedErr("Mixin contribution ${contribution.qname} has no target spec")
        if (!parent.isa(target)) return

        slot := contribution.slotOwn(tag, false)
        if (slot == null) return
        previous := matches[slot.qname]
        if (previous != null && previous !== slot)
          throw UnsupportedErr("Ambiguous mixin property for ${parent.qname}.${tag}: ${slot.qname}")
        matches[slot.qname] = slot
      }
    }

    if (matches.size > 1)
    {
      names := matches.keys.sort.join(", ")
      throw UnsupportedErr("Ambiguous mixin property for ${parent.qname}.${tag}: ${names}")
    }
    return matches.vals.first ?: parent.slot(tag, false)
  }

  private Void instanceMember(Str property, Spec type, Obj val, Str indent)
  {
    if (val == Marker.val)
    {
      w(indent).w("xetoRdf:hasMarker ").w(property).w(" ;").nl
      return
    }

    if (type.isRef)
    {
      ref := val as Ref ?: throw UnsupportedErr("Expected Ref for ${property}, not ${val.typeof}")
      instanceRefValue(property, ref, indent)
      return
    }

    if (type.isMultiRef)
    {
      instanceMultiRef(property, val, indent)
      return
    }

    if (type.qname == "sys::TimeZone")
    {
      w(indent).w(property).w(" ")
      typedLiteral(val, type, property)
      w(" ;").nl
      return
    }

    if (type.isEnum)
    {
      if (type.qname == "sys::Unit")
      {
        unit := val as Unit ?: throw UnsupportedErr("Expected Unit for ${property}, not ${val.typeof}")
        w(indent).w(property).w(" ").w(qudt.unit(unit)).w(" ;").nl
        return
      }
      if (type.qname == "sys::UnitQuantity")
      {
        quantity := val as UnitQuantity
          ?: throw UnsupportedErr("Expected UnitQuantity for ${property}, not ${val.typeof}")
        w(indent).w(property).w(" ").qname("sys::UnitQuantity.${quantity.name}").w(" ;").nl
        return
      }
      // haystack fidelity carries an enum value as its Str key
      key := val as Str
      if (key == null)
      {
        scalar := val as Scalar
          ?: throw UnsupportedErr("Expected ${type.qname} enum value for ${property}, not ${val.typeof}")
        if (scalar.qname != type.qname)
          throw UnsupportedErr("Expected ${type.qname} enum value for ${property}, not ${scalar.qname}")
        key = scalar.val
      }
      if (type.enum.spec(key, false) == null)
        throw UnsupportedErr("Invalid ${type.qname} value: ${key}")
      w(indent).w(property).w(" ").literal(key).w("^^xsd:string ;").nl
      return
    }

    if (type.isList)
    {
      instanceList(property, type, val, indent)
      return
    }

    if (type.isDict)
    {
      nested := val as Dict ?: throw UnsupportedErr("Expected Dict for ${property}, not ${val.typeof}")
      w(indent).w(property).w(" ")
      inlineDict(nested, type, indent)
      w(" ;").nl
      return
    }

    if (type.isScalar && !type.isRef)
    {
      num := val as Number
      if (type.qname == "sys::Number" && num != null && num.unit != null)
      {
        w(indent).w(property).w(" [").nl
        quantityMembers(property, num, indent)
        w(indent).w("] ;").nl
        return
      }
      w(indent).w(property).w(" ")
      typedLiteral(val, type, property)
      w(" ;").nl
      return
    }

    if (type.qname == "sys::Obj")
    {
      actual := instanceValueSpec(val)
      if (actual == null || actual.qname == "sys::Obj")
        throw UnsupportedErr("RDF Obj value type is ambiguous for ${property}: ${val.typeof}")
      instanceMember(property, actual, val, indent)
      return
    }

    throw UnsupportedErr("RDF instance value mapping not supported for ${property} of ${type.qname}")
  }

  private Void quantityMembers(Str property, Number num, Str indent)
  {
    unit := num.unit ?: throw UnsupportedErr("Expected unit-bearing Number for ${property}")
    value := doubleLexical(num.toFloat.toStr, property)
    w(indent).w("  a qudt:QuantityValue ;").nl
    w(indent).w("  qudt:numericValue ").literal(value).w("^^xsd:double ;").nl
    iri := qudt.unit(unit)
    if (qudt.ambiguousUnitNames.containsKey(iri))
      w(indent).w("  xetoRdf:unitName ").literal(unit.name).w("^^xsd:string ;").nl
    w(indent).w("  qudt:unit ").w(iri).nl
  }

  private Void instanceMultiRef(Str property, Obj val, Str indent)
  {
    if (val is Ref)
    {
      instanceRefValue(property, val, indent)
      return
    }

    refs := val as List
    if (refs != null)
    {
      if (refs.isEmpty) w(indent).w("xetoRdf:emptyMultiRef ").w(property).w(" ;").nl
      refs.each |item|
      {
        ref := item as Ref ?: throw UnsupportedErr("Expected Ref item for ${property}, not ${item.typeof}")
        instanceRefValue(property, ref, indent)
      }
      return
    }

    // Source-declared MultiRef blocks remain Dicts in Lib.instances; their
    // generated slots carry the same refs returned by instantiated Ref[].
    dict := val as Dict ?: throw UnsupportedErr("Expected Ref, Ref[], or MultiRef Dict for ${property}, not ${val.typeof}")
    empty := true
    dict.each |item, name|
    {
      if (name == "id" || name == "spec") return
      ref := item as Ref ?: throw UnsupportedErr("Expected Ref item for ${property}.${name}, not ${item.typeof}")
      empty = false
      instanceRefValue(property, ref, indent)
    }
    if (empty) w(indent).w("xetoRdf:emptyMultiRef ").w(property).w(" ;").nl
  }

  private Void instanceRefValue(Str property, Ref ref, Str indent)
  {
    w(indent).w(property).w(" ").id(ref).w(" ;").nl
  }

  private Void inlineDict(Dict nested, Spec context, Str indent)
  {
    w("[").nl
    inlineMembers(nested, context, indent)
    w(indent).w("]")
  }

  private Void inlineMembers(Dict nested, Spec context, Str indent)
  {
    nestedSpec := !nested.has("spec") && context.isDict ? context : instanceSpec(nested)
    w(indent).w("  a ").qname(nestedSpec.qname).w(" ;").nl
    nestedId := nested["id"]
    if (nestedId != null)
    {
      w(indent).w("  xetoRdf:sourceId ")
      type := instanceValueSpec(nestedId)
      if (nestedId is Ref) id(nestedId)
      else if (type != null && type.isScalar && !type.isMarker &&
               type.qname != "sys::Unit" && type.qname != "sys::UnitQuantity" &&
               (nestedId as Number)?.unit == null)
        typedLiteral(nestedId, type, "id")
      else w("[]")
      w(" ;").nl
    }
    instanceMembers(nested, nestedSpec, indent + "  ")
    nestedSpec.slots.each |s| { if (s.isChoice) instanceChoice(nested, s) }
  }

  private Void instanceList(Str property, Spec listType, Obj val, Str indent)
  {
    items := val as List ?: throw UnsupportedErr("Expected List for ${property}, not ${val.typeof}")
    of := listType.of(false)
    validateListItemType(listType, of)

    w(indent).w(property).w(" (")
    if (!items.isEmpty) nl
    items.each |item|
    {
      w(indent).w("  ")
      instanceListItem(property, of, item, indent + "  ")
      nl
    }
    if (!items.isEmpty) w(indent)
    w(") ;").nl
  }

  private Void instanceListItem(Str property, Spec? declaredType, Obj item, Str indent)
  {
    type := declaredType ?: instanceValueSpec(item)
    if (type == null)
      throw UnsupportedErr("RDF list item type not known for ${property}: ${item.typeof}")
    if (declaredType == null) validateListItemType(type, type)

    if (type.isMarker)
    {
      if (item !== Marker.val) throw UnsupportedErr("Expected Marker item for ${property}, not ${item.typeof}")
      w("xetoRdf:markerValue")
      return
    }
    if (type.isScalar)
    {
      num := item as Number
      if (num != null && num.unit != null)
        throw UnsupportedErr("RDF quantity list item mapping not supported for ${property}")
      typedLiteral(item, type, property)
      return
    }

    if (type.isDict)
    {
      nested := item as Dict ?: throw UnsupportedErr("Expected Dict item for ${property}, not ${item.typeof}")
      inlineDict(nested, type, indent)
      return
    }

    throw UnsupportedErr("RDF list item mapping not supported for ${property}: ${type.qname}")
  }

  private Spec? instanceValueSpec(Obj val)
  {
    scalar := val as Scalar
    return scalar == null ? ns.specOf(val, false) : resolveSpec(scalar.qname)
  }

  private Void instanceChoice(Dict instance, Spec slot)
  {
    selected := instanceChoiceSelections(instance, slot)
    instanceProperties(slot, slot.qname).each |property|
    {
      selected.each |x|
      {
        w("  ").qname(property).w(" ").qname(x.qname).w(" ;").nl
      }
    }
  }

  private Spec[] instanceChoiceSelections(Dict instance, Spec slot)
  {
    selected := choiceMembers(slot).findAll |candidate| { MChoice.hasChoiceMarkers(instance, candidate) }
    return XetoUtil.excludeSupertypes(selected)
  }

  private Spec instanceSpec(Dict instance)
  {
    spec := ns.specOf(instance, false)
    if (spec != null) return spec

    specRef := instance["spec"] as Ref
    qname := specRef?.toStr
    lib := curLib
    if (qname != null && lib != null && qname.startsWith("${lib.name}::"))
      return lib.spec(qname[qname.index("::") + 2..-1])

    throw UnknownSpecErr(qname ?: instance.typeof.qname)
  }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  private Lib? curLib
  private Bool wrotePrefixes
  private Str:Spec? instanceMemberSpecs := [:]
  private Bool instancesOnly
  private Bool schemaOnly
  private Str? baseUri
  private [Str:Str]? sourceIdByIri
  private Str? indexedNamespace
  private Str:Bool quantityKeys := [:]
  private RdfQudtMap? qudtRef

  private RdfQudtMap qudt()
  {
    qudtRef ?: (qudtRef = RdfQudtMap.load)
  }

  ** Convert library to its RDF URI
  private Str libUri(Lib lib)
  {
    "http://xeto.dev/rdf/${lib.name}-${lib.version}"
  }

  private Void checkProjectNamespace(Str name, Version version, Lib? current := null)
  {
    namespace := "http://xeto.dev/rdf/${name}-${version}#"
    if (baseUri == namespace)
      throw ArgErr("project baseUri ${baseUri} equals the active library namespace for $name")
    // Encoded local IDs cannot introduce the library namespace's '#' separator.
    if (!baseUri.startsWith(namespace) || indexedNamespace == namespace) return
    indexedNamespace = namespace
    sourceIdByIri = [:]
    lib := current ?: ns.lib(name)
    lib.specs.each |spec| { indexSpecId(namespace, spec) }
    lib.eachInstance |rec| { registerQualifiedId(namespace, rec.id.id) }
  }

  private Void indexSpecId(Str namespace, Spec spec)
  {
    registerQualifiedId(namespace, spec.qname)
    spec.slotsOwn.each |slot| { indexSpecId(namespace, slot) }
    spec.globalsOwn.each |slot| { indexSpecId(namespace, slot) }
  }

  private Void registerQualifiedId(Str namespace, Str qname)
  {
    local := qname[qname.index("::")+2..-1]
    registerId(qname, namespace + Uri.encodeToken(local, Uri.sectionFrag))
  }

  private Void registerId(Str id, Str iri)
  {
    ids := sourceIdByIri
    if (ids == null || !iri.startsWith(baseUri)) return
    previous := ids[iri]
    if (previous == null) ids[iri] = id
    else if (previous != id)
      throw ArgErr("Xeto IDs @${previous} and @${id} both map to $iri with project baseUri $baseUri")
  }

  ** Output a library name as a prefix; turtle spec isn't clear what
  ** is allowed, but NCName in XML namespaces allows dot
  private This prefix(Str libName)
  {
    w(libName)
  }

  ** Turn Xeto qname into RDF URI
  private Str qnameToUri(Str qname)
  {
    requireQNameLibrary(qname, "RDF name")
    return qname.replace("::", ":")
  }

  ** Output Xeto lib::name qualified name
  private This qname(Str qname)
  {
    return w(qnameToUri(qname))
  }

  ** Output Xeto lib::name qualified name
  private This id(Ref id)
  {
    qname := id.toStr
    sep := qname.index("::")
    if (sep == null || sep == 0 || sep + 2 >= qname.size || qname.index("::", sep + 2) != null)
    {
      // an unqualified ref such as a folio rec id mints its IRI from the
      // baseUri opt; without the opt we stay fail-closed
      if (baseUri != null)
      {
        iri := baseUri + Uri.encodeToken(qname, Uri.sectionFrag)
        registerId(qname, iri)
        return w("<").w(iri).w(">")
      }
      throw UnsupportedErr("RDF instance id or reference is not library-qualified: ${qname}")
    }

    libName := qname[0..<sep]
    local := qname[sep + 2..-1]
    lib := requireLibrary(libName)
    if (sourceIdByIri != null) registerQualifiedId(libUri(lib) + "#", qname)

    // Keep ordinary Xeto qnames readable. Ref ids may also contain schemes
    // such as `op:name` and `filetype:json`; those are legal RDF fragments
    // but not legal prefixed names, so write their full versioned IRI.
    if (isSafePrefixedLocal(local))
      return w(libName).w(":").w(local)

    encoded := Uri.encodeToken(local, Uri.sectionFrag)
    return w("<").w(libUri(lib)).w("#").w(encoded).w(">")
  }

  private Void validateQName(Str qname, Str kind)
  {
    sep := qname.index("::")
    invalid := sep == null || sep == 0 || sep + 2 >= qname.size ||
      qname.index("::", sep + 2) != null || qname[sep + 2..-1].contains(":") ||
      qname.contains(" ") || qname.contains("\t") || qname.contains("\r") ||
      qname.contains("\n") || qname.contains("<") || qname.contains(">") ||
      qname.contains("\"") || qname.contains("\\")
    if (invalid) throw UnsupportedErr("${kind} is not QName-compatible: ${qname}")
  }

  ** Resolve a qname against the pinned namespace before emitting its prefix.
  private Lib requireQNameLibrary(Str qname, Str kind)
  {
    validateQName(qname, kind)
    sep := qname.index("::") ?: throw UnsupportedErr("${kind} is not QName-compatible: ${qname}")
    return requireLibrary(qname[0..<sep])
  }

  ** Resolve one library to the concrete version selected by this namespace.
  private Lib requireLibrary(Str name)
  {
    lib := curLib?.name == name ? curLib : ns.lib(name, false)
    if (lib == null)
      throw UnsupportedErr("Concrete Xeto library version unavailable for ${name}")
    return lib
  }

  ** A Namespace promises one pinned version per library. Check that invariant
  ** explicitly so RDF export also fails closed for custom Namespace providers.
  private Void validateNamespaceVersions(Lib lib)
  {
    selected := Str:Version[:]
    selected[lib.name] = lib.version
    ns.versions.each |libVersion|
    {
      previous := selected[libVersion.name]
      if (previous != null && previous != libVersion.version)
        throw UnsupportedErr("Ambiguous Xeto library version for ${libVersion.name}: ${previous} and ${libVersion.version}")
      selected[libVersion.name] = libVersion.version
    }
  }

  ** Return true when a local name can follow a Turtle prefix without escaping.
  private Bool isSafePrefixedLocal(Str local)
  {
    if (local.isEmpty || local.endsWith(".")) return false
    return local.all |char, index|
    {
      if (char.isAlphaNum && char < 128) return true
      if (char == '_') return true
      if (index > 0 && (char == '-' || char == '.')) return true
      return false
    }
  }

  ** Parse one Xeto Number through Fantom's binary Float value and use its
  ** stable shortest round-trippable spelling as the xsd:double lexical form.
  private Str doubleLexical(Str source, Str context)
  {
    if (source == "NaN" || source == "INF" || source == "-INF") return source
    value := Float.fromStr(source, false)
    if (value == null)
      throw UnsupportedErr("Invalid RDF double for ${context}: ${source}")
    if (value.isNaN) return "NaN"
    if (value == Float.posInf) return "INF"
    if (value == Float.negInf) return "-INF"
    return value.toStr.replace("e", "E")
  }

  ** Quoted string literal
  private This literal(Str s)
  {
    return w(stringLiteral(s))
  }

  ** Turtle and SPARQL share the same quoted-string escapes.
  internal static Str stringLiteral(Str s)
  {
    out := StrBuf().addChar('"')
    s.each |char|
    {
      switch (char)
      {
        case '\b': out.add("\\b")
        case '\f': out.add("\\f")
        case '\n': out.add("\\n")
        case '\r': out.add("\\r")
        case '\t': out.add("\\t")
        case '\\': out.add("\\\\")
        case '"':  out.add("\\\"")
        default:
          if (char <= 0x1f || char == 0x7f) out.add("\\u").add(char.toHex(4).upper)
          else out.addChar(char)
      }
    }
    return out.addChar('"').toStr
  }

//////////////////////////////////////////////////////////////////////////
// Fields
//////////////////////////////////////////////////////////////////////////

  private Bool needsUnitNames
  private Int multiRefListCount
  private Str[] pendingMultiRefLists := [,]
  private Int firstInlineIndex
  private |->Void|[] pendingInline := [,]
  private Bool isSys
  private Bool resultConstraints
  private Bool fieldConstraintsByTag
  private Spec[] pendingResultShapes := Spec[,]
  private static const Regex queryPathRef := Regex<|(?:[A-Za-z_][A-Za-z0-9_]*|[A-Za-z_][A-Za-z0-9_]*\.[A-Za-z_][A-Za-z0-9_]*|[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*::[A-Za-z_][A-Za-z0-9_]*\.[A-Za-z_][A-Za-z0-9_]*)|>
}

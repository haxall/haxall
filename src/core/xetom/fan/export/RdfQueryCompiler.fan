// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
using xeto
using haystack

** Resolve Query names from one library and match records across the active namespace.
** Recreate the compiler when the schema or its versions change.
class RdfQueryCompiler
{
  new make(Namespace ns, Lib lib)
  {
    RdfExporter.checkNamespacePrefixes(ns)
    RdfExporter.checkLibraryPrefix(lib.name)
    this.ns = ns
    this.lib = lib
    this.prefixByNamespace = RdfSparqlTerms.prefixesFor(RdfExporter.namespaceVersions(ns, lib))
    addLibrary(lib)
  }

  private Void addLibrary(Lib library)
  {
    previous := libraries[library.name]
    if (previous != null)
    {
      if (previous.version != library.version) throw ArgErr("Conflicting library versions: ${library.name}")
      return
    }
    libraries[library.name] = library
    library.depends.each |dep| { addLibrary(ns.lib(dep.name)) }
  }

  ** Resolve meaning without producing SPARQL or SHACL.
  RdfQueryPlan resolve(Str querySlot)
  {
    return resolveDefinition(querySlot, false)
  }

  private Spec querySpec(Str querySlot)
  {
    local := querySlot
    queryLib := lib
    querySep := local.index("::")
    if (querySep != null)
    {
      queryLib = libraries[local[0..<querySep]] ?: throw ArgErr("Unknown Query library: $querySlot")
      local = local[querySep+2..-1]
    }
    dot := local.indexr(".") ?: throw ArgErr("Expected Owner.query: $querySlot")
    owner := queryLib.spec(local[0..<dot])
    query := RdfExporter.instanceSlot(owner, local[dot+1..-1], libraries.vals)
      ?: throw ArgErr("Unknown Query: $querySlot")
    return query
  }

  private RdfQueryPlan resolveDefinition(Str querySlot, Bool allowBody)
  {
    query := querySpec(querySlot)
    if (query.type.qname != "sys::Query" || (!allowBody && !query.slots.list.isEmpty))
      throw UnsupportedErr("Expected a Query without a named body: $querySlot")
    via := query.meta["via"] as Str
    inverse := query.meta["inverse"] as Str
    direction := RdfQueryDirection.forward
    if (inverse != null)
    {
      if (via != null) throw UnsupportedErr("via and inverse are mutually exclusive: $querySlot")
      if (!inverse.contains("::")) throw UnsupportedErr("inverse must name a fully qualified Query: $inverse")
      inverseName := inverse
      sep := inverseName.index("::")
      inverseLib := libraries[inverseName[0..<sep]] ?: throw ArgErr("Unknown inverse Query library: $inverse")
      localInverse := inverseName[sep+2..-1]
      dotInverse := localInverse.indexr(".") ?: throw ArgErr("Invalid inverse Query name: $inverse")
      inverseOwner := inverseLib.spec(localInverse[0..<dotInverse], false) ?: throw ArgErr("Unknown inverse Query owner: $inverse")
      referenced := inverseOwner.slot(localInverse[dotInverse+1..-1], false) ?: throw ArgErr("Unknown inverse Query: $inverse")
      if (!referenced.isQuery) throw UnsupportedErr("inverse must reference a Query: $inverse")
      via = referenced.meta["via"] as Str ?: throw UnsupportedErr("Referenced inverse Query must have via: $inverse")
      direction = RdfQueryDirection.inverse
    }
    if (via == null) throw UnsupportedErr("Missing via or inverse: $querySlot")
    repetition := via.endsWith("+") ? RdfQueryRepetition.oneOrMore : RdfQueryRepetition.oneHop
    tag := repetition == RdfQueryRepetition.oneOrMore ? via[0..<-1] : via
    step := tag == "id" ? RdfQueryStep.identity : (tag == "spec" ? RdfQueryStep.specReference : RdfQueryStep.reference)
    if (tag.isEmpty || !tag.all |ch| { ch.isAlphaNum && ch < 128 || ch == '_' })
      throw UnsupportedErr("via must name one tag, optionally followed by +: $querySlot")
    target := query.of(false) ?: throw UnsupportedErr("Missing of: $querySlot")
    if (!RdfQueryResultShaclShapes.isRecordType(target))
      throw UnsupportedErr("of must be a record type or a compound of record types: $querySlot")

    propertyIri := step == RdfQueryStep.identity ? null :
      (step == RdfQueryStep.specReference ? iri("sys::spec") : RdfExporter.tagIri(tag))
    traversal := RdfReferenceTraversal(tag, propertyIri, repetition, direction, step)
    sugar := target.isSugar ? resolveSugar(target) : null
    return RdfQueryPlan(query.qname, target, traversal, matchingClassIris(target),
      iri("sys::Entity"), RdfExporter.rdfNamespace + "hasMarker", sugar)
  }

  ** SHACL Core fitting predicate; this does not validate the target's fields.
  internal Str fittingShape(Spec target)
  {
    // A dependency's Ref or inline shape can be applied to downstream records.
    nominal := fittingClasses(matchingClassIris(target))
    if (!target.isSugar) return nominal
    sugar := resolveSugar(target)
    structural := [fittingClasses(sugar.anchorClassIris)]
    sugar.constraints.each |constraint|
    {
      path := RdfQuerySparqlCompiler.iriToken(constraint.storedTagIri)
      switch (constraint.kind)
      {
        case RdfSugarValueKind.markerPresence:
          marker := RdfQuerySparqlCompiler.iriToken(RdfExporter.rdfNamespace + "hasMarker")
          structural.add("sh:property [ sh:path $marker ; sh:hasValue $path ]")
        case RdfSugarValueKind.presence:
          owners := constraint.choiceOwnerIris.map |id->Str| { RdfQuerySparqlCompiler.iriToken(id) }
          stored := constraint.storedOwnerIris.map |id->Str| { RdfQuerySparqlCompiler.iriToken(id) }
          structural.add(storedPresence(path, owners, stored))
        case RdfSugarValueKind.string:
          literal := RdfExporter.stringLiteral(constraint.value)
          structural.add("sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:in ( $literal ${literal}^^<http://www.w3.org/2001/XMLSchema#string> ) ] ; sh:qualifiedMinCount 1 ]")
        case RdfSugarValueKind.enumKey:
          literal := RdfExporter.stringLiteral(constraint.value)
          datatype := RdfQuerySparqlCompiler.iriToken(constraint.enumIri)
          structural.add("sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:in ( $literal ${literal}^^<http://www.w3.org/2001/XMLSchema#string> ${literal}^^$datatype ) ] ; sh:qualifiedMinCount 1 ]")
        case RdfSugarValueKind.boolean:
          structural.add("sh:property [ sh:path $path ; sh:hasValue $constraint.value ]")
        case RdfSugarValueKind.integer:
          structural.add("sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:or ( [ sh:datatype <http://www.w3.org/2001/XMLSchema#integer> ] [ sh:datatype <http://www.w3.org/2001/XMLSchema#double> ] ) ; sh:minInclusive $constraint.value ; sh:maxInclusive $constraint.value ] ; sh:qualifiedMinCount 1 ]")
        case RdfSugarValueKind.number:
          structural.add(exactNumberShape(path, constraint.value.toStr))
        case RdfSugarValueKind.quantity:
          quantity := (RdfQuantityInvariant)constraint.value
          unit := RdfQuerySparqlCompiler.iriToken(quantity.unitIri)
          name := ""
          if (quantity.unitName != null)
          {
            literal := RdfExporter.stringLiteral(quantity.unitName)
            name = " ; sh:property [ sh:path <http://xeto.dev/rdf#unitName> ; sh:qualifiedValueShape [ sh:in ( $literal ${literal}^^<http://www.w3.org/2001/XMLSchema#string> ) ] ; sh:qualifiedMinCount 1 ]"
          }
          numeric := exactNumberShape("<http://qudt.org/schema/qudt/numericValue>", quantity.magnitude.toStr)
          structural.add("sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:property [ sh:path <http://qudt.org/schema/qudt/unit> ; sh:hasValue $unit ]$name ; $numeric ] ; sh:qualifiedMinCount 1 ]")
        default: throw UnsupportedErr("Unsupported sugar value kind")
      }
    }
    return "sh:or ( [ $nominal ] [ " + structural.join(" ; ") + " ] )"
  }

  private static Str exactNumberShape(Str path, Str magnitude)
  {
    datatype := "<http://www.w3.org/2001/XMLSchema#double>"
    bound := "\"${magnitude}\"^^$datatype"
    return "sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:datatype $datatype ; sh:minInclusive $bound ; sh:maxInclusive $bound ] ; sh:qualifiedMinCount 1 ]"
  }

  internal static Str storedPresence(Str path, Str[] choiceOwnerTerms, Str[] storedOwnerTerms)
  {
    owners := choiceOwnerTerms.join(" ")
    computed := "sh:not [ sh:property [ sh:path rdf:type ; sh:qualifiedValueShape [ sh:in ( $owners ) ] ; sh:qualifiedMinCount 1 ] ]"
    guard := owners.isEmpty ? "" : " ; " + computed
    if (!owners.isEmpty && !storedOwnerTerms.isEmpty)
    {
      terms := storedOwnerTerms.join(" ")
      guard = " ; sh:or ( [ $computed ] [ sh:property [ sh:path rdf:type ; sh:qualifiedValueShape [ sh:in ( $terms ) ] ; sh:qualifiedMinCount 1 ] ] )"
    }
    evidence := RdfQuerySparqlCompiler.iriToken(RdfExporter.rdfNamespace + "hasMarker")
    empty := RdfQuerySparqlCompiler.iriToken(RdfExporter.rdfNamespace + "emptyMultiRef")
    return "sh:or ( [ sh:property [ sh:path $path ; sh:minCount 1 ]$guard ] [ sh:property [ sh:path [ sh:alternativePath ( $evidence $empty ) ] ; sh:hasValue $path ] ] )"
  }

  internal static Spec[] choiceOwners(Namespace ns, Spec[] candidates, Lib[] libs, Str name, Bool checksLookupRecords, Spec? explicitTargetAnchor := null)
  {
    // A lookup record inside any anchor also carries the RDF Entity type.
    entity := ns.spec("sys::Entity")
    owners := checksLookupRecords && !candidates.contains(entity) ? candidates.dup.add(entity) : candidates
    return owners.findAll |s|
    {
      declarations := storedFieldDeclarations(ns, s, name, libs)
      // Any number of ordinary globals give the same answer: this tag is stored.
      if (declarations.all |slot| { slot.isGlobal && !slot.type.isChoice }) return false
      if (s == entity && !candidates.contains(entity) && declarations.size > 1 &&
          declarations.all |slot| { slot.isGlobal } &&
          candidates.all |type| { RdfExporter.instanceSlotDeclarations(type, name, libs).any |slot| { !slot.isGlobal } })
        return false
      // A record with competing Choice globals already fails export. An
      // unrelated declaration cannot supply a stored value for this selector.
      if (declarations.size > 1 && s != entity && explicitTargetAnchor != null && !s.isa(explicitTargetAnchor)) return false
      return RdfExporter.uniqueInstanceSlot(s, name, declarations)?.isChoice == true
    }
  }

  internal static Spec[] concreteStoredOwners(Namespace ns, Lib[] libs, Str name, Spec[]? candidates := null)
  {
    entity := RdfExporter.instanceSlotDeclarations(ns.spec("sys::Entity"), name, libs)
    if (entity.size != 1 || !entity.first.isGlobal || !entity.first.isChoice) return Spec[,]
    return (candidates ?: recordDefinitions(libs)).findAll |s|
    {
      slots := RdfExporter.instanceSlotDeclarations(s, name, libs)
      return slots.size == 1 && !slots.first.isGlobal && !slots.first.isChoice
    }
  }

  private static Str fittingClasses(Str[] classes)
  {
    if (classes.isEmpty) return "sh:in ()"
    return "sh:or ( " + classes.dup.sort.map |c->Str| { "[ sh:class ${RdfQuerySparqlCompiler.iriToken(c)} ]" }.join(" ") + " )"
  }

  private Lib[] activeLibraries()
  {
    libs := ns.libs.dup
    if (!libs.contains(lib)) libs.add(lib)
    return libs
  }

  private once Spec[] activeRecordDefinitions() { recordDefinitions(activeLibraries) }

  private Str[] matchingClassIris(Spec target)
  {
    return activeRecordDefinitions.findAll |s| { s.fits(target) }.map |s->Str| { iri(s.qname) }.sort
  }

  private RdfSugarMatch resolveSugar(Spec target)
  {
    sugar := target.sugar
    anchors := Str[,]
    candidates := activeRecordDefinitions.findAll |s| { s.isa(sugar.anchor) }
    candidates.each |s| { anchors.add(iri(s.qname)) }
    activeLibs := activeLibraries
    entity := ns.spec("sys::Entity")
    includesLookup := candidates.contains(entity) && !entity.fits(target)
    structural := candidates
    if (includesLookup)
    {
      // Every lookup record carries sys:Entity, even outside the emitted class list.
      lookupTypes := activeRecordDefinitions.findAll |s| { RdfQueryResultShaclShapes.isRecordType(s) }
      structural = candidates.dup.addAll(lookupTypes).unique
    }
    // Only classes in the compiled nominal branch can skip the presence test.
    structural = structural.exclude |s| { s.fits(target) }
    constraints := RdfSugarConstraint[,]
    sugar.constraints.each |slot, name|
    {
      value := slot.meta["val"]
      kind := RdfSugarValueKind.presence
      Str? enumIri
      if (RdfExporter.isLiteralEnum(slot.type))
      {
        kind = RdfSugarValueKind.enumKey
        enumIri = iri(slot.type.qname)
        value = (value as Scalar)?.val ?: value.toStr
      }
      else if (!slot.isMarker)
      {
        switch (slot.type.qname)
        {
          case "sys::Str": kind = RdfSugarValueKind.string
          case "sys::Bool": kind = RdfSugarValueKind.boolean
          case "sys::Int": kind = RdfSugarValueKind.integer
          case "sys::Number": kind = RdfSugarValueKind.number
          default: throw UnsupportedErr("${slot.qname}: sugar invariant requires Str, Bool, Int, or finite Number")
        }
      }
      if (kind == RdfSugarValueKind.number)
      {
        number := value as Number
        if (number == null || number.isSpecial)
          throw UnsupportedErr("${slot.qname}: sugar invariant requires a finite Number")
        if (number.unit != null)
        {
          kind = RdfSugarValueKind.quantity
          value = RdfQuantityInvariant(number.toFloat, number.unit)
        }
      }
      owners := Str[,]
      stored := Str[,]
      if (kind == RdfSugarValueKind.presence)
      {
        ambiguousOnEntity := storedFieldDeclarations(ns, entity, name, activeLibs).size > 1
        markerOnly := structural.all |s|
        {
          declarations := storedFieldDeclarations(ns, s, name, activeLibs)
          return declarations.size == 1 && declarations.first.type.isMarker &&
            (!declarations.first.isGlobal || !ambiguousOnEntity)
        }
        if (markerOnly && name != "id" && name != "spec") kind = RdfSugarValueKind.markerPresence
        else if (!structural.isEmpty)
        {
          owners = choiceOwners(ns, structural, activeLibs, name, true).map |s->Str| { iri(s.qname) }.sort
          stored = concreteStoredOwners(ns, activeLibs, name, structural).map |s->Str| { iri(s.qname) }.sort
        }
      }
      constraints.add(RdfSugarConstraint(RdfExporter.tagIri(name), kind, value, enumIri, owners, stored))
    }
    return RdfSugarMatch(anchors.sort, constraints)
  }

  private static Spec[] storedFieldDeclarations(Namespace ns, Spec candidate, Str name, Lib[] libs)
  {
    declarations := RdfExporter.instanceSlotDeclarations(candidate, name, libs)
    if (!declarations.isEmpty) return declarations
    effective := candidate.isType ? ns.specx(candidate) : candidate
    slots := effective.slots.getAll(name)
    return slots.isEmpty ? effective.globals.getAll(name) : slots
  }

  ** Bind a source and produce all artifacts needed by standard RDF tools.
  RdfQueryArtifacts compile(Str querySlot, Str subjectIri)
  {
    plan := resolve(querySlot)
    return RdfQueryArtifacts(plan, selectQuery(plan, null), selectQuery(plan, subjectIri),
      RdfQueryInputShaclCompiler(plan).compile(subjectIri),
      RdfQueryResultShaclShapes.compile(ns, plan.resultType))
  }

  private Str selectQuery(RdfQueryPlan plan, Str? subjectIri)
  {
    terms := RdfSparqlTerms(prefixByNamespace)
    body := RdfQuerySparqlCompiler(plan, terms).compile(subjectIri)
    return terms.document(body)
  }

  ** Compile independent requirement matches and SHACL cardinality. The temporary
  ** graph is validation evidence, not stored data or queryNamed assignments.
  RdfQueryBodyValidationArtifacts compileBodyValidation(Str querySlot, Str subjectIri)
  {
    query := querySpec(querySlot)
    plan := resolveDefinition(querySlot, true)
    terms := RdfSparqlTerms(prefixByNamespace)
    compiler := RdfQuerySparqlCompiler(plan, terms)
    extent := query.slots.isEmpty ? "" : compiler.compile(subjectIri)
    claimExtent := query.slots.isEmpty ? "" : compiler.compile(subjectIri, "?claim")
    keys := Str:Str[:]
    anchors := Str:Str[][:]
    query.slots.each |member, key| { keys[member.qname] = key; anchors[key] = Str[,] }
    activeRecordDefinitions.each |candidate|
    {
      for (Spec? s := candidate; s != null; s = s.base)
      {
        key := keys[s.qname]
        if (key == null) continue
        anchors[key].add(iri(candidate.qname))
        break
      }
    }
    all := Str[,]
    anchors.each |values| { all.addAll(values) }
    anyAnchor := anchorFilter(terms, all)
    subject := terms.iri(subjectIri)
    branches := Str[,]
    shapes := StrBuf().add("@prefix sh: <http://www.w3.org/ns/shacl#> .\n")
    names := Str:Str[:]
    query.slots.each |member, key|
    {
      matching := RdfQuerySparqlCompiler(planForTarget(plan, member), terms).renderResultMatch
      anchor := anchorFilter(terms, anchors[key])
      claimAnchor := anchorFilter(terms, anchors[key], "?claim")
      claim := "SELECT ?claim WHERE { { $claimExtent } FILTER($claimAnchor) }"
      predicateIri := iri("${query.qname}.$key")
      predicate := terms.iri(predicateIri)
      branches.add("{ { $extent } FILTER($anchor) BIND($predicate AS ?requirement) }")
      branches.add("{ { $extent } FILTER(!($anyAnchor)) $matching FILTER NOT EXISTS { { $claim } } BIND($predicate AS ?requirement) }")
      min := member.isMaybe ? 0 : 1
      shapes.add("[] a sh:NodeShape ; sh:targetNode ${RdfQuerySparqlCompiler.iriToken(subjectIri)} ; sh:property [ sh:path ${RdfQuerySparqlCompiler.iriToken(predicateIri)} ; sh:minCount $min ; sh:maxCount 1 ] .\n")
      names[predicateIri] = key
    }
    matches := branches.isEmpty ? "FILTER(false)" : branches.join(" UNION\n")
    return RdfQueryBodyValidationArtifacts(plan.querySlot,
      terms.document("CONSTRUCT { $subject ?requirement ?result } WHERE { $matches }"),
      RdfQueryInputShaclCompiler(plan).compile(subjectIri), shapes.toStr, names)
  }

  private RdfQueryPlan planForTarget(RdfQueryPlan original, Spec target)
  {
    if (!RdfQueryResultShaclShapes.isRecordType(target))
      throw UnsupportedErr("Query requirement must be a record type: $target.qname")
    return RdfQueryPlan(original.querySlot, target, original.traversal, matchingClassIris(target),
      original.recordClassIri, original.markerPredicateIri,
      target.isSugar ? resolveSugar(target) : null)
  }

  ** Membership established by exported nominal subclass paths.
  ** Union edges point from alternatives to the union, never the reverse.
  internal static Bool hasNominalClassPath(Spec candidate, Spec target)
  {
    if (candidate.qname == target.qname) return true
    if (candidate.isAnd && candidate.ofs(false) != null &&
        candidate.ofs.any |base| { hasNominalClassPath(base, target) }) return true
    if (target.isOr && target.ofs(false) != null &&
        target.ofs.any |base| { hasNominalClassPath(candidate, base) }) return true
    if (candidate.isCompound) return false
    return candidate.base != null && hasNominalClassPath(candidate.base, target)
  }

  ** Record type identities shared by selection and returned-record constraints.
  internal static Spec[] recordDefinitions(Lib[] libraries)
  {
    definitions := Str:Spec[:]
    libraries.each |library|
    {
      library.types.each |type| { definitions[type.qname] = type }
      // Contributions are not record types, but their Query members are valid
      // declared record types and must participate in selection and claims.
      library.types.list.dup.addAll(library.mixins.list).each |Spec type|
      {
        type.slots.each |slot|
        {
          if (!slot.isQuery) return
          slot.slots.each |member| { definitions[member.qname] = member }
        }
      }
    }
    return definitions.vals
  }

  private Str anchorFilter(RdfSparqlTerms terms, Str[] classes, Str resultVar := "?result")
  {
    if (classes.isEmpty) return "false"
    values := classes.map |s->Str| { terms.iri(s) }.join(" ")
    predicate := terms.iri(iri("sys::spec"))
    return "EXISTS { $resultVar $predicate ?declaredSpec . VALUES ?declaredSpec { $values } }"
  }

  private Str iri(Str qname)
  {
    sep := qname.index("::") ?: throw ArgErr("Expected qualified name: $qname")
    name := qname[0..<sep]
    library := libraries[name] ?: ns.lib(name)
    local := Uri.encodeToken(qname[sep+2..-1], Uri.sectionFrag)
    return "${RdfExporter.libUri(library)}#$local"
  }

  private Namespace ns
  private Lib lib
  private Str:Str prefixByNamespace
  private Str:Lib libraries := [:]
}

** Portable validation of a Query body's requirement counts.
const class RdfQueryBodyValidationArtifacts
{
  internal new make(Str querySlot, Str constructSparql, Str inputShapes,
                    Str bodyShapes, Str:Str requirementNameByIri)
  {
    this.querySlot = querySlot
    this.constructSparql = constructSparql
    this.inputShapes = inputShapes
    this.bodyShapes = bodyShapes
    this.requirementNameByIri = requirementNameByIri.toImmutable
  }
  const Str querySlot
  const Str constructSparql
  const Str inputShapes
  const Str bodyShapes
  const Str:Str requirementNameByIri
}

//////////////////////////////////////////////////////////////////////////
// RdfQueryPlan
//////////////////////////////////////////////////////////////////////////

** Resolved query meaning. Only the compiler constructs a plan; callers cannot
** change its selected type independently of its result classes.
const class RdfQueryPlan
{
  internal new make(Str querySlot, Spec resultType, RdfReferenceTraversal traversal,
                    Str[] resultClassIris, Str recordClassIri,
                    Str markerPredicateIri, RdfSugarMatch? sugar := null)
  {
    this.querySlot = querySlot
    this.resultType = resultType
    this.traversal = traversal
    this.resultClassIris = resultClassIris.toImmutable
    this.recordClassIri = recordClassIri
    this.markerPredicateIri = markerPredicateIri
    this.sugar = sugar
  }

  const Str querySlot
  const Spec resultType
  const RdfReferenceTraversal traversal
  const Str[] resultClassIris
  const Str recordClassIri
  ** Record-existence class used by plans compiled before the name changed.
  @Deprecated Str entityClassIri() { recordClassIri }
  const Str markerPredicateIri
  const RdfSugarMatch? sugar
}

** Structural fallback, independent of traversal and returned-record validation.
const class RdfSugarMatch
{
  internal new make(Str[] anchors, RdfSugarConstraint[] constraints)
  {
    this.anchorClassIris = anchors.toImmutable
    this.constraints = constraints.toImmutable
  }
  const Str[] anchorClassIris
  const RdfSugarConstraint[] constraints
}

const class RdfSugarConstraint
{
  internal new make(Str storedTagIri, RdfSugarValueKind kind, Obj? value, Str? enumIri, Str[] choiceOwnerIris, Str[] storedOwnerIris)
  {
    this.choiceOwnerIris = choiceOwnerIris.toImmutable
    this.storedOwnerIris = storedOwnerIris.toImmutable
    this.storedTagIri = storedTagIri
    this.kind = kind
    this.enumIri = enumIri
    this.value = value
  }
  const Str[] choiceOwnerIris
  const Str[] storedOwnerIris
  const Str storedTagIri
  const Str? enumIri
  const RdfSugarValueKind kind
  const Obj? value
}

enum class RdfSugarValueKind { presence, markerPresence, string, enumKey, boolean, integer, number, quantity }

internal const class RdfQuantityInvariant
{
  new make(Float magnitude, Unit unit)
  {
    this.magnitude = magnitude
    mappings := RdfQudtMap.load
    term := mappings.unit(unit)
    parts := term.split(':')
    unitIri = RdfExporter.vocabularyNamespaces.getChecked(parts.first) + parts.last
    unitName = mappings.ambiguousUnitNames.containsKey(term) ? unit.name : null
  }

  const Float magnitude
  const Str unitIri
  const Str? unitName
}

** The tag's RDF properties and the number of steps are independent choices.
const class RdfReferenceTraversal
{
  internal new make(Str tag, Str? propertyIri, RdfQueryRepetition repetition, RdfQueryDirection direction, RdfQueryStep step)
  {
    this.tag = tag
    this.propertyIri = propertyIri
    this.repetition = repetition
    this.direction = direction
    this.step = step
  }
  const Str tag
  const Str? propertyIri
  const RdfQueryRepetition repetition
  const RdfQueryDirection direction
  const RdfQueryStep step
}

enum class RdfQueryRepetition { oneHop, oneOrMore }
enum class RdfQueryDirection { forward, inverse }
enum class RdfQueryStep { reference, identity, specReference }

** Portable output: check inputs, execute SELECT, then optionally validate
** returned identities using resultShapes against the complete input graph.
const class RdfQueryArtifacts
{
  internal new make(RdfQueryPlan plan, Str sparql, Str boundSparql,
                    Str inputShapes, RdfQueryResultShaclShapes resultShapes)
  {
    this.plan = plan
    this.sparql = sparql
    this.boundSparql = boundSparql
    this.inputShapes = inputShapes
    this.resultShapes = resultShapes
  }
  const RdfQueryPlan plan
  const Str sparql
  const Str boundSparql
  const Str inputShapes
  const RdfQueryResultShaclShapes resultShapes
}

//////////////////////////////////////////////////////////////////////////
// RdfQuerySparqlCompiler
//////////////////////////////////////////////////////////////////////////

** Prefixes belong to one SPARQL document, including its nested SELECTs.
internal class RdfSparqlTerms
{
  new make(Str:Str prefixByNamespace) { this.prefixByNamespace = prefixByNamespace }

  static Str:Str prefixesFor(Str:Version versions)
  {
    prefixes := Str:Str[:]
    RdfExporter.vocabularyNamespaces.each |uri, label| { prefixes[uri] = label }
    versions.each |version, name|
    {
      prefixes[RdfExporter.libUriForVersion(name, version) + "#"] = name
    }
    // A library named tag owns that Turtle prefix.
    if (!versions.containsKey("tag")) prefixes[RdfExporter.tagNamespace] = "tag"
    return prefixes.ro
  }

  Str iri(Str iri)
  {
    i := (iri.indexr("#") ?: -1).max(iri.indexr("/") ?: -1)
    if (i >= 0)
    {
      namespace := iri[0..i]
      label := prefixByNamespace[namespace]
      local := iri[i+1..-1]
      if (label != null && RdfExporter.isSafePrefixedLocal(local))
      {
        used[label] = namespace
        return "${label}:$local"
      }
    }
    return RdfQuerySparqlCompiler.iriToken(iri)
  }

  Str document(Str body)
  {
    out := StrBuf()
    used.keys.sort.each |label| { out.add("PREFIX ${label}: <${used[label]}>\n") }
    return out.add(body).toStr
  }

  private Str:Str prefixByNamespace
  private Str:Str used := [:]
}

** Serialize the supported semantic constructs as a unique, unordered SELECT.
internal class RdfQuerySparqlCompiler
{
  new make(RdfQueryPlan plan, RdfSparqlTerms terms) { this.plan = plan; this.terms = terms }

  private RdfSparqlTerms terms

  Str compile(Str? subjectIri := null, Str resultVar := "?result")
  {
    out := StrBuf().add("SELECT DISTINCT $resultVar WHERE {\n")
    if (subjectIri != null) out.add("  VALUES ?subject { ${terms.iri(subjectIri)} }\n")
    switch (plan.traversal.step)
    {
      case RdfQueryStep.identity: out.add("  BIND(?subject AS $resultVar)\n")
      case RdfQueryStep.reference:
      case RdfQueryStep.specReference:
        path := terms.iri(plan.traversal.propertyIri)
        path = directionPrefix + path
        path += repetitionSuffix(plan.traversal.repetition)
        out.add("  ?subject $path $resultVar .\n")
      default: throw UnsupportedErr("Unsupported query step")
    }
    out.add("  $resultVar a ${terms.iri(plan.recordClassIri)} .\n")
    out.add("  FILTER(isIRI($resultVar))\n")
    out.add(renderResultMatch(resultVar))
    return out.add("}\n").toStr
  }

  internal Str renderResultMatch(Str resultVar := "?result")
  {
    out := StrBuf()
    nominal := typeMatch(plan.resultClassIris, resultVar)
    sugar := plan.sugar
    if (sugar == null) out.add("  FILTER($nominal)\n")
    else
    {
      // The nominal branch already accepts these classes without inspecting fields.
      nominalClasses := Str:Bool[:]
      plan.resultClassIris.each |iri| { nominalClasses[iri] = true }
      structuralClasses := sugar.anchorClassIris.exclude |iri| { nominalClasses.containsKey(iri) }
      if (structuralClasses.isEmpty) return "  FILTER($nominal)\n"
      predicates := [typeMatch(structuralClasses, resultVar)]
      sugar.constraints.each |constraint, index|
      {
        property := terms.iri(constraint.storedTagIri)
        value := "?sugarValue$index"
        stored := "EXISTS { $resultVar $property $value ."
        switch (constraint.kind)
        {
          case RdfSugarValueKind.markerPresence:
            predicates.add("EXISTS { $resultVar ${terms.iri(plan.markerPredicateIri)} $property . }")
          case RdfSugarValueKind.presence:
            empty := terms.iri(RdfExporter.rdfNamespace + "emptyMultiRef")
            owners := constraint.choiceOwnerIris
            guard := owners.isEmpty ? "" : " FILTER(!" + typeMatch(owners, resultVar) + ")"
            if (!owners.isEmpty && !constraint.storedOwnerIris.isEmpty)
              guard = " FILTER(!" + typeMatch(owners, resultVar) + " || " + typeMatch(constraint.storedOwnerIris, resultVar) + ")"
            predicates.add("($stored$guard } || EXISTS { $resultVar (${terms.iri(plan.markerPredicateIri)}|$empty) $property . })")
          case RdfSugarValueKind.string: predicates.add("$stored FILTER($value = ${RdfExporter.stringLiteral(constraint.value)}) }")
          case RdfSugarValueKind.enumKey:
            key := RdfExporter.stringLiteral(constraint.value)
            datatype := terms.iri(constraint.enumIri)
            predicates.add("$stored FILTER(sameTerm($value, ${key}^^$datatype) || $value = $key) }")
          case RdfSugarValueKind.boolean: predicates.add("$stored FILTER($value = $constraint.value) }")
          case RdfSugarValueKind.integer:
            integer := terms.iri("http://www.w3.org/2001/XMLSchema#integer")
            double := terms.iri("http://www.w3.org/2001/XMLSchema#double")
            predicates.add("$stored FILTER(datatype($value) IN ($integer, $double) && $value = $constraint.value) }")
          case RdfSugarValueKind.number: predicates.add("$stored " + doubleFilter(value, constraint.value.toStr) + " }")
          case RdfSugarValueKind.quantity:
            quantity := (RdfQuantityInvariant)constraint.value
            unit := terms.iri(quantity.unitIri)
            name := ""
            if (quantity.unitName != null)
            {
              predicate := terms.iri(RdfExporter.rdfNamespace + "unitName")
              name = " $value $predicate ?unitName$index . FILTER(?unitName$index = ${RdfExporter.stringLiteral(quantity.unitName)})"
            }
            unitPredicate := terms.iri("http://qudt.org/schema/qudt/unit")
            numericPredicate := terms.iri("http://qudt.org/schema/qudt/numericValue")
            numeric := "?magnitude$index"
            predicates.add("$stored $value $unitPredicate $unit ; $numericPredicate $numeric .$name " + doubleFilter(numeric, quantity.magnitude.toStr) + " }")
          default: throw UnsupportedErr("Unsupported sugar constraint: $constraint.kind")
        }
      }
      structural := predicates.join(" && ")
      out.add("  FILTER($nominal || ($structural))\n")
    }
    return out.toStr
  }

  private Str doubleFilter(Str variable, Str magnitude)
  {
    datatype := terms.iri("http://www.w3.org/2001/XMLSchema#double")
    return "FILTER(datatype($variable) = $datatype && $variable = \"$magnitude\"^^$datatype)"
  }

  private Str directionPrefix()
  {
    switch (plan.traversal.direction)
    {
      case RdfQueryDirection.forward: return ""
      case RdfQueryDirection.inverse: return "^"
      default: throw UnsupportedErr("Unsupported query direction")
    }
  }

  private Str typeMatch(Str[] classes, Str resultVar)
  {
    values := classes.map |id->Str| { terms.iri(id) }.join(" ")
    return "EXISTS { $resultVar a ?resultType . VALUES ?resultType { $values } }"
  }

  private Str repetitionSuffix(RdfQueryRepetition repetition)
  {
    switch (repetition)
    {
      case RdfQueryRepetition.oneHop: return ""
      case RdfQueryRepetition.oneOrMore: return "+"
      default: throw UnsupportedErr("Unsupported query repetition: $repetition")
    }
  }

  ** Both syntaxes use absolute IRI tokens, never interpolated raw user text.
  internal static Str iriToken(Str iri)
  {
    if (!iri.contains(":") || iri.any |ch| { ch <= 32 || "<>\"{}|^`\\".containsChar(ch) })
      throw ArgErr("Invalid RDF IRI: $iri")
    return "<$iri>"
  }

  private RdfQueryPlan plan
}

//////////////////////////////////////////////////////////////////////////
// RdfQueryInputShaclCompiler
//////////////////////////////////////////////////////////////////////////

** Check source existence and native dereference errors. These are execution
** preconditions, separate from conformance of returned records.
internal class RdfQueryInputShaclCompiler
{
  new make(RdfQueryPlan plan) { this.plan = plan }

  Str compile(Str subjectIri)
  {
    source := RdfQuerySparqlCompiler.iriToken(subjectIri)
    recordClass := RdfQuerySparqlCompiler.iriToken(plan.recordClassIri)
    startingRecord := "@prefix sh: <http://www.w3.org/ns/shacl#> .\n" +
      "@prefix rdf: <http://www.w3.org/1999/02/22-rdf-syntax-ns#> .\n" +
      "[] a sh:NodeShape ; sh:targetNode $source ; sh:nodeKind sh:IRI ;\n" +
      "sh:property [ sh:path rdf:type ; sh:hasValue $recordClass ]\n"
    switch (plan.traversal.step)
    {
      case RdfQueryStep.identity: return startingRecord + ".\n"
      case RdfQueryStep.reference:
      case RdfQueryStep.specReference: return startingRecord + referenceChecks(recordClass)
      default: throw UnsupportedErr("Unsupported query step")
    }
  }

  private Str referenceChecks(Str recordClass)
  {
    path := RdfQuerySparqlCompiler.iriToken(plan.traversal.propertyIri)
    checks := StrBuf()
    checks.add("sh:property [ sh:path $path ; sh:nodeKind sh:IRI ; sh:message \"Invalid reference value: expected an IRI\" ] ;\n")
    marker := RdfQuerySparqlCompiler.iriToken(plan.markerPredicateIri)
    checks.add("sh:property [ sh:path $marker ; sh:not [ sh:in ( $path ) ] ; sh:message \"Invalid reference value: Marker\" ]")
    traversal := checks.toStr
    switch (plan.traversal.repetition)
    {
      case RdfQueryRepetition.oneHop: traversal = checks.toStr
      case RdfQueryRepetition.oneOrMore:
        traversal = "sh:property [ sh:path [ sh:zeroOrMorePath $path ] ; sh:node [ $traversal ] ]"
      default: throw UnsupportedErr("Unsupported query repetition: ${plan.traversal.repetition}")
    }
    // Inverse scans all records with the tag, rather than the source's outgoing
    // component. Direct inverse only compares IDs and needs no dereference checks.
    switch (plan.traversal.direction)
    {
      case RdfQueryDirection.forward: traversal = ";\n" + traversal
      case RdfQueryDirection.inverse:
        switch (plan.traversal.repetition)
        {
          case RdfQueryRepetition.oneHop: traversal = ""
          case RdfQueryRepetition.oneOrMore:
            traversal = ".\n[] a sh:NodeShape ; sh:targetClass $recordClass ; sh:or ( [ sh:nodeKind sh:BlankNode ] [ ${checks} ] )"
          default: throw UnsupportedErr("Unsupported query repetition")
        }
      default: throw UnsupportedErr("Unsupported query direction")
    }
    return "$traversal .\n"
  }

  private RdfQueryPlan plan
}

//////////////////////////////////////////////////////////////////////////
// RdfQueryResultShaclShapes
//////////////////////////////////////////////////////////////////////////

** Reusable constraints for records returned by a Query's 'of' type.
** Consumers add sh:targetNode after execution; these shapes have no targets.
const class RdfQueryResultShaclShapes
{
  internal static Bool isRecordType(Spec type)
  {
    if (type.isDict) return true
    members := type.ofs(false)
    return members != null && !members.isEmpty && members.all |member| { isRecordType(member) }
  }

  static RdfQueryResultShaclShapes compile(Namespace ns, Spec resultType)
  {
    if (!isRecordType(resultType)) throw UnsupportedErr("Query-result conformance requires a record type: ${resultType.qname}")
    buffer := Buf()
    exporter := RdfExporter((MNamespace)ns, buffer.out, Etc.dict0)
    exporter.queryResultShapes(resultType).flush
    iri := "http://xeto.dev/rdf/${resultType.lib.name}-${resultType.lib.version}#${resultType.name}/constraints"
    return make(buffer.flip.readAllStr, iri)
  }

  private new make(Str turtleShapes, Str resultShapeIri)
  {
    this.turtleShapes = turtleShapes
    this.resultShapeIri = resultShapeIri
  }

  const Str turtleShapes
  const Str resultShapeIri
}

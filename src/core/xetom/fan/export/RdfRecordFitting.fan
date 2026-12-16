// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
using xeto
using haystack

** Resolve the type and field tests used by Ref and inline SHACL constraints.
internal class RdfRecordFitting
{
  new make(Namespace ns, Lib lib)
  {
    RdfExporter.checkNamespacePrefixes(ns)
    RdfExporter.checkLibraryPrefix(lib.name)
    this.ns = ns
    this.lib = lib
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
      path := iriToken(constraint.storedTagIri)
      switch (constraint.kind)
      {
        case RdfSugarValueKind.markerPresence:
          marker := iriToken(RdfExporter.rdfNamespace + "hasMarker")
          structural.add("sh:property [ sh:path $marker ; sh:hasValue $path ]")
        case RdfSugarValueKind.presence:
          owners := constraint.choiceOwnerIris.map |id->Str| { iriToken(id) }
          stored := constraint.storedOwnerIris.map |id->Str| { iriToken(id) }
          structural.add(storedPresence(path, owners, stored))
        case RdfSugarValueKind.string:
          literal := RdfExporter.stringLiteral(constraint.value)
          structural.add("sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:in ( $literal ${literal}^^<http://www.w3.org/2001/XMLSchema#string> ) ] ; sh:qualifiedMinCount 1 ]")
        case RdfSugarValueKind.enumKey:
          literal := RdfExporter.stringLiteral(constraint.value)
          datatype := iriToken(constraint.enumIri)
          structural.add("sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:in ( $literal ${literal}^^<http://www.w3.org/2001/XMLSchema#string> ${literal}^^$datatype ) ] ; sh:qualifiedMinCount 1 ]")
        case RdfSugarValueKind.boolean:
          structural.add("sh:property [ sh:path $path ; sh:hasValue $constraint.value ]")
        case RdfSugarValueKind.integer:
          structural.add("sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:or ( [ sh:datatype <http://www.w3.org/2001/XMLSchema#integer> ] [ sh:datatype <http://www.w3.org/2001/XMLSchema#double> ] ) ; sh:minInclusive $constraint.value ; sh:maxInclusive $constraint.value ] ; sh:qualifiedMinCount 1 ]")
        case RdfSugarValueKind.number:
          structural.add(exactNumberShape(path, constraint.value.toStr))
        case RdfSugarValueKind.quantity:
          quantity := (RdfQuantityInvariant)constraint.value
          unit := iriToken(quantity.unitIri)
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
    evidence := iriToken(RdfExporter.rdfNamespace + "hasMarker")
    return "sh:or ( [ sh:property [ sh:path $path ; sh:minCount 1 ]$guard ] [ sh:property [ sh:path $evidence ; sh:hasValue $path ] ] )"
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
    return "sh:or ( " + classes.dup.sort.map |c->Str| { "[ sh:class ${iriToken(c)} ]" }.join(" ") + " )"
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
      lookupTypes := activeRecordDefinitions.findAll |s| { isRecordType(s) }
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
        if (isMarkerOnly(name, structural, activeLibs)) kind = RdfSugarValueKind.markerPresence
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

  private Bool isMarkerOnly(Str name, Spec[] candidates, Lib[] libs)
  {
    if (name == "id" || name == "spec") return false
    ambiguousOnEntity := storedFieldDeclarations(ns, ns.spec("sys::Entity"), name, libs).size > 1
    return candidates.all |s|
    {
      declarations := storedFieldDeclarations(ns, s, name, libs)
      return declarations.size == 1 && declarations.first.type.isMarker &&
        (!declarations.first.isGlobal || !ambiguousOnEntity)
    }
  }

  private static Spec[] storedFieldDeclarations(Namespace ns, Spec candidate, Str name, Lib[] libs)
  {
    declarations := RdfExporter.instanceSlotDeclarations(candidate, name, libs)
    if (!declarations.isEmpty) return declarations
    effective := candidate.isType ? ns.specx(candidate) : candidate
    slots := effective.slots.getAll(name)
    return slots.isEmpty ? effective.globals.getAll(name) : slots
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

  internal static Bool isRecordType(Spec type)
  {
    if (type.isDict) return true
    members := type.ofs(false)
    return members != null && !members.isEmpty && members.all |member| { isRecordType(member) }
  }

  ** Include named Query members when computing record type relationships.
  internal static Spec[] recordDefinitions(Lib[] libraries)
  {
    definitions := Str:Spec[:]
    libraries.each |library|
    {
      library.types.each |type| { definitions[type.qname] = type }
      // Contributions are not record types, but their Query members are valid
      // declared record types and must participate in reference fitting.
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

  internal static Str iriToken(Str iri)
  {
    if (!iri.contains(":") || iri.any |ch| { ch <= 32 || "<>\"{}|^`\\".containsChar(ch) })
      throw ArgErr("Invalid RDF IRI: $iri")
    return "<$iri>"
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
  private Str:Lib libraries := [:]
}

** Structural alternatives to type membership.
internal const class RdfSugarMatch
{
  internal new make(Str[] anchors, RdfSugarConstraint[] constraints)
  {
    this.anchorClassIris = anchors.toImmutable
    this.constraints = constraints.toImmutable
  }
  const Str[] anchorClassIris
  const RdfSugarConstraint[] constraints
}

internal const class RdfSugarConstraint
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

internal enum class RdfSugarValueKind { presence, markerPresence, string, enumKey, boolean, integer, number, quantity }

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

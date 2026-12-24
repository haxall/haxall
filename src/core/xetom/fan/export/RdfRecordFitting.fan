// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
using xeto
using haystack

** Resolve the type and field tests used by Ref and inline SHACL constraints.
internal class RdfRecordFitting
{
  new make(Namespace ns, Lib lib)
  {
    this.ns = ns
    // Include downstream types and a temporary library that isn't installed yet.
    this.libraries = ns.libs.dup
    if (!libraries.contains(lib)) libraries.add(lib)
  }

  ** SHACL Core fitting predicate; this does not validate the target's fields.
  internal Str fittingShape(Spec target)
  {
    definitions := recordSpecs(libraries)
    nominal := classConstraint(definitions.findAll |s| { s.fits(target) })
    if (!target.isSugar) return nominal

    sugar := target.sugar
    anchors := definitions.findAll |s| { s.isa(sugar.anchor) }
    structural := [classConstraint(anchors)]
    candidates := anchors
    entity := ns.spec("sys::Entity")
    if (anchors.contains(entity) && !entity.fits(target))
    {
      // Every lookup record carries sys:Entity, even outside the anchor classes.
      lookupTypes := definitions.findAll |s| { isRecordType(s) }
      candidates = anchors.dup.addAll(lookupTypes).unique
    }
    // Nominal matches bypass the structural field tests.
    candidates = candidates.exclude |s| { s.fits(target) }
    sugar.constraints.each |slot, name|
    {
      path := iriToken(RdfExporter.tagIri(name))
      structural.add(slot.isMarker ? presenceShape(path, name, candidates) : invariantShape(path, slot))
    }
    return "sh:or ( [ $nominal ] [ " + structural.join(" ; ") + " ] )"
  }

  private static Str classConstraint(Spec[] classes)
  {
    if (classes.isEmpty) return "sh:in ()"
    return "sh:or ( " + specIriTerms(classes).map |term->Str| { "[ sh:class $term ]" }.join(" ") + " )"
  }

  private Str presenceShape(Str path, Str name, Spec[] candidates)
  {
    if (isMarkerOnly(name, candidates))
    {
      marker := iriToken(RdfExporter.rdfNamespace + "hasMarker")
      return "sh:property [ sh:path $marker ; sh:hasValue $path ]"
    }
    if (candidates.isEmpty) return storedPresenceShape(path, Str[,], Str[,])
    owners := choiceOwners(ns, candidates, libraries, name, true)
    stored := storedSlotOwners(ns, libraries, name, candidates)
    return storedPresenceShape(path, specIriTerms(owners), specIriTerms(stored))
  }

  private static Str invariantShape(Str path, Spec slot)
  {
    value := slot.meta["val"]
    if (RdfExporter.isLiteralEnum(slot.type))
      return stringShape(path, (value as Scalar)?.val ?: value.toStr, slot.type)

    switch (slot.type.qname)
    {
      case "sys::Str": return stringShape(path, value)
      case "sys::Bool": return "sh:property [ sh:path $path ; sh:hasValue $value ]"
      case "sys::Int":
        return "sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:or ( [ sh:datatype <http://www.w3.org/2001/XMLSchema#integer> ] [ sh:datatype <http://www.w3.org/2001/XMLSchema#double> ] ) ; sh:minInclusive $value ; sh:maxInclusive $value ] ; sh:qualifiedMinCount 1 ]"
      case "sys::Number":
        number := value as Number
        if (number == null || number.isSpecial)
          throw UnsupportedErr("${slot.qname}: sugar invariant requires a finite Number")
        if (number.unit == null) return exactNumberShape(path, number.toStr)
        return quantityShape(path, number)
      default: throw UnsupportedErr("${slot.qname}: sugar invariant requires Str, Bool, Int, or finite Number")
    }
  }

  private static Str stringShape(Str path, Str value, Spec? enumType := null)
  {
    literal := RdfExporter.stringLiteral(value)
    typed := enumType == null ? "" : " ${literal}^^${iriToken(specIri(enumType))}"
    return "sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:in ( $literal ${literal}^^<http://www.w3.org/2001/XMLSchema#string>$typed ) ] ; sh:qualifiedMinCount 1 ]"
  }

  private static Str quantityShape(Str path, Number number)
  {
    mappings := RdfQudtMap.load
    term := mappings.unit(number.unit)
    parts := term.split(':')
    unit := iriToken(RdfExporter.vocabularyNamespaces.getChecked(parts.first) + parts.last)
    name := ""
    if (mappings.ambiguousUnitNames.containsKey(term))
      name = " ; " + stringShape("<http://xeto.dev/rdf#unitName>", number.unit.name)
    numeric := exactNumberShape("<http://qudt.org/schema/qudt/numericValue>", number.toFloat.toStr)
    return "sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:property [ sh:path <http://qudt.org/schema/qudt/unit> ; sh:hasValue $unit ]$name ; $numeric ] ; sh:qualifiedMinCount 1 ]"
  }

  private static Str exactNumberShape(Str path, Str magnitude)
  {
    datatype := "<http://www.w3.org/2001/XMLSchema#double>"
    bound := "\"${magnitude}\"^^$datatype"
    return "sh:property [ sh:path $path ; sh:qualifiedValueShape [ sh:datatype $datatype ; sh:minInclusive $bound ; sh:maxInclusive $bound ] ; sh:qualifiedMinCount 1 ]"
  }

  internal static Str storedPresenceShape(Str path, Str[] choiceOwnerTerms, Str[] storedOwnerTerms)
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

  internal static Spec[] storedSlotOwners(Namespace ns, Lib[] libs, Str name, Spec[]? candidates := null)
  {
    entity := RdfExporter.instanceSlotDeclarations(ns.spec("sys::Entity"), name, libs)
    if (entity.size != 1 || !entity.first.isGlobal || !entity.first.isChoice) return Spec[,]
    return (candidates ?: recordSpecs(libs)).findAll |s|
    {
      slots := RdfExporter.instanceSlotDeclarations(s, name, libs)
      return slots.size == 1 && !slots.first.isGlobal && !slots.first.isChoice
    }
  }

  private Bool isMarkerOnly(Str name, Spec[] candidates)
  {
    if (name == "id" || name == "spec") return false
    ambiguousOnEntity := storedFieldDeclarations(ns, ns.spec("sys::Entity"), name, libraries).size > 1
    return candidates.all |s|
    {
      declarations := storedFieldDeclarations(ns, s, name, libraries)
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
  internal static Spec[] recordSpecs(Lib[] libraries)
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

  private static Str iriToken(Str iri)
  {
    if (!iri.contains(":") || iri.any |ch| { ch <= 32 || "<>\"{}|^`\\".containsChar(ch) })
      throw ArgErr("Invalid RDF IRI: $iri")
    return "<$iri>"
  }

  private static Str[] specIriTerms(Spec[] specs)
  {
    return specs.map |s->Str| { specIri(s) }.sort.map |id->Str| { iriToken(id) }
  }

  private static Str specIri(Spec spec)
  {
    // Keep the full path for named Query members.
    local := XetoUtil.qnameToName(spec.qname) ?: throw ArgErr("Expected qualified name: $spec.qname")
    return "${RdfExporter.libUri(spec.lib)}#${Uri.encodeToken(local, Uri.sectionFrag)}"
  }

  private Namespace ns
  private Lib[] libraries
}

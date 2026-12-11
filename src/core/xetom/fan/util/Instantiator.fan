//
// Copyright (c) 2025, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   26 Apr 2025  Brian Frank  Pull out from XetoUtil
//

using util
using xeto
using haystack

**
** Instantiator implements Namespace.instantiate with support
** for default values, graph instantiate, and pluggable options
**
** Public options:
**   - `genIds`: generate ids for entity and comp dicts
**   - `graph`: marker tag to return Dict[] and generate child queries
**   - `useSlotSpec`: marker to use a named query slot qname such as
**     'Vav.points.zoneTemp' as the spec tag instead of its type
**   - `abstract`: marker to supress error if spec is abstract
**   - `haystack`: marker tag to use Haystack level data fidelity
** Extended private use options:
**   - `graphInclude`: map of Str:Str of qnames to explicitly include in graph
**   - `conn`: connector to bind, must be dict of `{id:@x, addrSpec:@FooAddr}`
**
@Js
class Instantiator
{
  new make(MNamespace ns, Dict opts)
  {
if (opts.has("id")) throw UnsupportedErr("id opt no longer supported")
    this.ns       = ns
    this.opts     = opts
    this.fidelity = XetoUtil.optFidelity(opts)
    this.parent   = opts["parent"] as Dict
    this.isGraph  = opts.has("graph")
    this.genIds   = opts.has("genIds") || this.isGraph
    this.useSlotSpec = opts.has("useSlotSpec")
    this.graphInclude = opts["graphInclude"] as Str:Str
    this.addTestTag = opts["addTestTag"] as Str
    initConnOpts
  }

//////////////////////////////////////////////////////////////////////////
// instantiate
//////////////////////////////////////////////////////////////////////////

  ** Instantiate default value of spec
  Obj? instantiate(XetoSpec spec)
  {
    // input checks
    checks(spec)

    // handle non-dict types
    if (spec.isNone)          return null
    if (spec.type.isScalar)   return scalar(spec)
    if (spec.isList)          return list(spec)
    if (spec.isMultiRef)      return multiRef(spec)
    if (spec === ns.sys.dict) return Etc.dict0

    // interface bound to a type with a default value
    if (spec.isInterface)
    {
      defVal := spec.fantomType.field("defVal", false) ?: spec.fantomType.field("nullVal", false)
      if (defVal != null && defVal.isStatic) return defVal.get
    }

    // special handling for Obj
    if (spec.type === ns.sys.obj)
    {
       val := spec["val"]
       if (val != null) return val
    }

    // create dict
    dict := dict(spec)

    // graph vs dict
    if (isGraph)
      return graph(spec, dict)
    else
      return dict
  }

  ** Input argument checks
  private Void checks(XetoSpec spec)
  {
    meta := spec.m.meta
    if (meta.has("abstract") && opts.missing("abstract")) throw Err("Spec is abstract: $spec.qname")
  }

//////////////////////////////////////////////////////////////////////////
// Non-Dicts
//////////////////////////////////////////////////////////////////////////

  ** Instantiate a list
  private List list(XetoSpec spec)
  {
    of := XetoUtil.ofType(spec, false)
    listOf := of == null ? Obj# : of.fantomType
    if (of != null && of.isMaybe) listOf = of.base.fantomType.toNullable
    acc := List(listOf, 0)
    val := spec.meta["val"] as List
    if (val != null)
    {
      acc.capacity = val.size
      val.each |v|
      {
        acc.add(fidelity.coerce(v))
      }
    }
    return acc.toImmutable
  }

  ** MultiRef as non-empty list; default to sys::Ref default
  private Ref[] multiRef(XetoSpec spec)
  {
    // if single ref
    val := spec.meta["val"] ?: spec.type.meta["val"]
    if (val is Ref) return Ref[val]

    // not sure about this, do we want to leave it as slot
    // AST or turn it into list at compile time?
    acc := Ref[,]
    spec.slots.each |x| { acc.addNotNull(x.meta["val"] as Ref) }
    if (acc.isEmpty) acc.add(ns.sys.ref.meta["val"])
    return acc
  }

  ** Instantiate a scalar
  private Obj scalar(XetoSpec spec)
  {
    x := spec.meta["val"] ?: spec.type.meta["val"]
    if (x == null) x = ""
    return fidelity.coerce(x)
  }

//////////////////////////////////////////////////////////////////////////
// Dicts
//////////////////////////////////////////////////////////////////////////

  ** Instantiate a dict
  private Dict dict(XetoSpec spec)
  {
    // check for explicit default value
    val := spec.meta.get("val")
    if (val is Dict) return val

    // build up dict tags
    acc := Str:Obj[:]
    acc.ordered = true
    addId(acc, spec)
    addSpec(acc, spec)
    addDis(acc, spec)
    addSlots(acc, spec)
    addNavNameDis(acc, spec)
    addParentRefs(acc)
    if (addTestTag != null) acc[addTestTag] = Marker.val
    dict := Etc.dictFromMap(acc)

    // decode to Fantom type
    if (fidelity.isFull && spec.binding.isDict)
      dict = spec.binding.decodeDict(dict)

    return dict
  }

  ** Add id if specified in opts or we are generating graph
  private Void addId(Str:Obj acc, Spec spec)
  {
    if (genIds && (spec.isEntity || spec.isComp)) acc["id"] = genId
  }

  ** Always add the spec tag: the type, or with useSlotSpec a named
  ** query slot itself so the rec validates against that slot
  private Void addSpec(Str:Obj acc, Spec spec)
  {
    acc["spec"] = useSlotSpec && isQuerySlot(spec) ? spec.id : spec.type.id
  }

  ** Is spec a named slot of a query such as 'Vav.points.zoneTemp'.
  ** Auto named slots are positional constraints, not template slots.
  private static Bool isQuerySlot(Spec spec)
  {
    spec.parent != null && spec.parent.isQuery && !XetoUtil.isAutoName(spec.name)
  }

  ** A rec displayed by navName and disMacro must not also carry a dis
  ** tag which would take precedence; an authored dis default becomes
  ** the navName unless navName itself is authored
  private Void addNavNameDis(Str:Obj acc, Spec spec)
  {
    if (!acc.containsKey("disMacro")) return
    dis := acc.remove("dis")
    if (dis == null || spec.slot("navName", false)?.meta?.get("val") != null) return
    acc["navName"] = dis
    id := acc["id"] as Ref
    if (id != null) id.disVal = dis.toStr
  }

  ** Try to add reasonable default display tag
  private Void addDis(Str:Obj acc, Spec spec)
  {
    // don't add display if a slot dict value
    isSlot := spec.parent != null && !spec.parent.isQuery
    if (isSlot) return

    // generate default display name
    dis := XetoUtil.isAutoName(spec.name) ? spec.base.name : spec.name

    // if spec has siteRef, then assume we are doing navName
    if (spec.slot("siteRef", false) != null)
    {
      parentRef   := isPoint(spec) ? "equipRef" : "siteRef"
      acc["navName"]  = dis
      acc["disMacro"] = "\$$parentRef \$navName"
    }
    else
    {
      acc["dis"] = dis
    }

    // update id with display name
    id := acc["id"] as Ref
    if (id != null) id.disVal = dis
  }

  ** Add slots
  private Void addSlots(Str:Obj acc, Spec spec)
  {
    spec.slots.each |s|
    {
      if (skipSlot(spec, s)) return
      if (s.name == "enum") return acc.setNotNull("enum", enumDefault(s))
      acc.setNotNull(s.name, instantiate(s))
    }
  }

  ** Determine if we should skip a spec slot for instantiation purposes
  private Bool skipSlot(Spec parent, Spec slot)
  {
    if (slot.isQuery)  return true
    if (slot.isFunc)   return true
    if (slot.isChoice) return true // TODO: not sure about this one...
    if (slot.isMaybe && skipMaybe(slot)) return true

    // ref
    if (slot.isRef)
    {
      // don't default non-null ref slots to Ref default value "x"
      val := slot.get("val") as Ref
      if (val?.id == "x") return true
    }

    // skip FooAddr slots in a point (handled via conn)
    if (isPoint(parent) && isAddr(slot.type)) return true

    return false
  }

  ** Should we skip a maybe slot during instantiation
  internal static Bool skipMaybe(Spec slot)
  {
    // if slot defines its own explict value then use it
    ownMeta := slot.metaOwn
    if (slot.metaOwn.has("val")) return false

    // non-scalar types
    if (!slot.type.isScalar)
    {
      // if the slot defines its own slots
      if (!slot.slotsOwn.isEmpty) return false
    }

    // skip it
    return true
  }

  ** Generate an enum default for the "enum" tag itself
  private Obj? enumDefault(XetoSpec slot)
  {
    val := slot.get("val")
    if (val == null) return null
    if (val is Ref) return val
    s := val.toStr
    if (!s.isEmpty) return s
    return null
  }

  ** Try to add in parent refs
  private Void addParentRefs(Str:Obj acc)
  {
    parentId := parent?.get("id") as Ref
    if (parentId == null) return

    // TODO: temp hack for equip/point common use case
    checkParentRef(acc, parentId, "site")
    checkParentRef(acc, parentId, "system")
    checkParentRef(acc, parentId, "space")
    checkParentRef(acc, parentId, "equip")
  }

  private Void checkParentRef(Str:Obj acc, Ref parentId, Str tag)
  {
    refTag := tag + "Ref"
    if (parent.has(tag))
    {
      // site -> siteRef=parentId
      acc[refTag] = parentId
    }
    else if (parent.has(refTag))
    {
      // siteRef -> siteRef=parent.siteRef
      acc[refTag] = parent.get(refTag)
    }
  }

//////////////////////////////////////////////////////////////////////////
// Graph
//////////////////////////////////////////////////////////////////////////

  ** Instantiate a graph with queries
  Dict[] graph(XetoSpec spec, Dict root)
  {
    if (!isGraph) throw Err("must set graph opt")

    // push parent onto stack
    oldParent := this.parent
    this.parent  = root

    // recursively add constrained query children
    acc := Dict[,]
    acc.add(root)
    spec.slots.each |slot|
    {
      if (!slot.isQuery) return
      if (slot.slots.isEmpty) return
      addGraphQuery(acc, slot)
    }

    // restore parent from stack
    this.parent = oldParent

    return acc
  }

  ** Instantiate graph entities within given query
  private Void addGraphQuery(Dict[] acc, Spec query)
  {
    // TODO: need to treat attrs specially
    if (query.name == "attrs") return

    query.slots.each |x|
    {
      addGraphQuerySlot(acc, x)
    }
  }

  ** Instantiate one or zeor graph entity for given query slot
  private Void addGraphQuerySlot(Dict[] acc, Spec x)
  {
    // chck if we should skip it
    if (skipQuerySlot(x)) return null

    // instantiate as entities - graph mode will return Dict[]
    kids := instantiate(x) as List
    if (kids == null) return null

    // post-process first child only (only first maps to slot spec)
    kids.each |kid, i|
    {
      if (i == 0) kid = postProcessGraphQuerySlot(x, kid)
      acc.add(kid)
    }
  }

  ** Should we skip given query slot
  private Bool skipQuerySlot(Spec x)
  {
    if (graphInclude != null && !graphInclude.containsKey(x.qname)) return true
    return false
  }

  ** Post processing for query
  private Dict postProcessGraphQuerySlot(Spec recSlot, Dict rec)
  {
    // add connector info
    if (connId != null && isPoint(recSlot))
      rec = addConnAddr(recSlot, rec)

    return rec
  }

//////////////////////////////////////////////////////////////////////////
// Connector
//////////////////////////////////////////////////////////////////////////

  ** Init options: conn:{id, addrSpec}
  private Void initConnOpts()
  {
    c := opts["conn"] as Dict
    if (c == null) return

    // resolve required id tag
    this.connId = c.get("id") ?: throw Err("opts conn missing id")

    // resolve required addrSpec tag
    addrSpecId := c.get("addrSpec") as Ref ?: throw Err("opts conn missing addrSpec")
    this.connAddrSpec = ns.spec(addrSpecId.toStr)
  }

  ** Add connector tags
  private Dict addConnAddr(Spec ptSlot, Dict rec)
  {
    // find addr slot prototype
    Spec? addrSlot := null
    ptSlot.slots.each |x| { if (x.isa(connAddrSpec)) addrSlot = x }
    if (addrSlot == null) return rec

    // instantiate it
    addr := dict(addrSlot)
    addrVal := addr["addr"]
    if (addrVal == null) return rec

    // map to protocol specific tags
    name := connAddrSpec.name[0..-5].decapitalize
    markerTag  := name + "Point"
    connRefTag := name + "ConnRef"
    curTag     := name + "Cur"

    acc := Etc.dictToMap(rec)
    acc[markerTag]  = Marker.val
    acc[connRefTag] = connId
    acc[curTag]     = addrVal

    // TODO: special handling for bacnet, modbus, etc

    return Etc.dictFromMap(acc)
  }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  ** Is given spec a subtype of ph::Point
  Bool isPoint(Spec spec) { pointSpec !=null && spec.isa(pointSpec) }

  ** Is given spec a subtype of ph.protocols::ProtocolAddr
  Bool isAddr(Spec spec) { addrSpec !=null && spec.isa(addrSpec) }

  ** Spec for ph::Point
  once Spec? pointSpec() { ns.spec("ph::Point", false) }

  ** Spec for ph.protocols::ProtocolAddr
  once Spec? addrSpec() { ns.spec("ph.protocols::ProtocolAddr", false) }

//////////////////////////////////////////////////////////////////////////
// Overrides
//////////////////////////////////////////////////////////////////////////

  ** Generate an id for new dict or null
  protected Ref genId() { Ref.gen }

//////////////////////////////////////////////////////////////////////////
// Fields
//////////////////////////////////////////////////////////////////////////

  const MNamespace ns
  const Dict opts
  const XetoFidelity fidelity
  const Bool genIds
  const Bool useSlotSpec
  const Bool isGraph
  const Str? addTestTag
  private Dict? parent
  private [Str:Str]? graphInclude
  private Ref? connId
  private Spec? connAddrSpec
}


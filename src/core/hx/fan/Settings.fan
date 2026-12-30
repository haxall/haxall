//
// Copyright (c) 2021, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   30 Jun 2021  Brian Frank  Create
//

using concurrent
using xeto
using haystack

**
** Settings wraps an ext rec with statically typed fields.  The
** settings are declared as slots of the ext spec.  The Fantom class
** is tagged with '@Gen' and has an it-block constructor.  The
** 'xeto gen-fan' tool maps 'FooSettings' to the 'FooExt' spec and
** generates each field with its facet, type, and default.
**
** Example:
**
**      // xeto
**      ExampleExt: Ext {
**
**        // Max number of items
**        limit: Int 99
**
**        // Timeout for each request
**        timeout: Duration <restart> 3sec
**      }
**
**      // fantom
**      @Gen
**      const class ExampleSettings : Settings
**      {
**        new make(Dict d, |This| f) : super(d) { f(this) }
**
**        ** Max number of items
**        @Gen @Setting
**        const Int limit := 99
**
**        ** Timeout for each request
**        @Gen @Setting { meta = "restart" }
**        const Duration timeout := 3sec
**      }
**
** Run 'fan xeto gen-fan <lib>' after each change to the spec.
**
@Js
const class Settings : Dict
{
  ** Factory to create for given type and dict to wrap.  Invalid
  ** tag values are logged to the given callback if provided.  Fields
  ** are clamped to the minVal and maxVal of their facet.
  static Settings create(Type type, Dict meta, |Str|? onErr := null)
  {
    sets := Field:Obj?[:]
    type.fields.each |field|
    {
      // skip if not annotated with facet
      facet := field.facet(Setting#, false)
      if (facet == null) return

      // check if configured in wrapped dict
      val := meta[field.name]
      if (val == null) return

      // convenience for Int/Duration fields
      if (field.type == Int# && val is Number)
        val = ((Number)val).toInt
      else if (field.type == Duration# && val is Number && ((Number)val).isDuration)
        val = ((Number)val).toDuration
      else if (field.type == Bool# && val === Marker.val)
         val = true
      else if (field.type.fits(List#) && val is List)
      {
        try
          val = List((Type)(field.type.params.get("V") ?: Obj#)).addAll(val).toImmutable
        catch (Err e)
          {} // fall thru to onErr
      }

      // attempt to map from tag type to field type
      typeOk := val.typeof.fits(field.type.toNonNullable)
      if (typeOk)
        sets[field] = clamp(facet, val)
      else if (onErr != null)
        onErr("Invalid val $field.qname.toCode: $field.type != $val.typeof")
    }
    return type.make([meta, Field.makeSetFunc(sets)])
  }

  ** Clamp value to the minVal and maxVal of the field's facet
  private static Obj clamp(Setting facet, Obj val)
  {
    facet.decode |n, v|
    {
      if (n != "minVal" && n != "maxVal") return
      limit := toLimit(v as Number, val)
      if (limit == null) return
      if (n == "minVal" ? val < limit : val > limit) val = limit
    }
    return val
  }

  ** Convert limit to the type of the value, or null if they don't compare
  private static Obj? toLimit(Number? limit, Obj val)
  {
    if (limit == null) return null
    if (val is Int) return limit.toInt
    if (val is Duration) return limit.toDuration(false)
    num := val as Number
    if (num == null || (limit.unit != null && limit.unit != num.unit)) return null
    return Number(limit.toFloat, num.unit)
  }

  ** Sub constructor.
  new make(Dict meta) { this.metaRef = meta }

  ** Wrapped dict for this instance
  Dict meta() { metaRef }
  private const Dict metaRef

  ** Get a tag from wrapped dict
  @Operator override Obj? get(Str n) { meta.get(n) }

  ** Return if wrapped dict is empty
  override Bool isEmpty() { meta.isEmpty }

  ** Return if wrapped dict has given tag
  override Bool has(Str n) { meta.has(n) }

  ** Return if wrapped dict is missing given tag
  override Bool missing(Str n) { meta.missing(n) }

  ** Iterate the wrapped dict tags
  override Void each(|Obj, Str| f) { meta.each(f) }

  ** Iterate the wrapped dict tags until callback returns non-null
  override Obj? eachWhile(|Obj, Str->Obj?| f) { meta.eachWhile(f) }

  ** Trap on the wrapped dict
  override Obj? trap(Str n, Obj?[]? a := null) { meta.trap(n, a) }

  ** Get the field from a dict (not dict value). The dict must be a Settings
  ** instance and field must be annotated with Setting facet
  @NoDoc static Obj getField(Dict dict, Str name)
  {
    if (dict isnot Settings) throw ArgErr("Dict is not Settings")
    field := dict.typeof.field(name, false)
    if (field == null || !field.hasFacet(Setting#)) throw ArgErr("Invalid setting field: $field")
    return field.get(dict)
  }
}

**************************************************************************
** Setting
**************************************************************************

**
** Facet to annotate a [Settings] field.
**
@Js
facet class Setting
{
  ** Meta data for the def encoded as a Trio string
  const Str meta := ""

  ** Decode into meta tag name/value pairs
  @NoDoc Void decode(|Str name, Obj val| f)
  {
    if (!meta.isEmpty) TrioReader(meta.in).readDict.each |v, n| { f(n, v) }
  }
}


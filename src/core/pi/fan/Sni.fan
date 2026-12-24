//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   23 May 2026  Brian Frank  Creation
//   12 Sep 2026  Brian Frank  Move from ion
//

using concurrent
using util
using xeto
using haystack

**
** Sni models a Subject Navigation Identifier formatted as:
**
**     /provider/tail?params#frag
**
** A relative sni has only params, a fragment or both, such as
** "?view=table" or "#L10".  It is not a place to go to: add it to an
** absolute sni with `plus`.
**
** The string is the normalized form of a `sys::Uri`: the characters that
** end a section are escaped with a backslash, and a "%" is plain text.
** Build an sni from text with `plusName`, `set` and `setFrag`, which
** escape it.  `tail`, `get` and `frag` are the text without escapes.
**
@Js
const class Sni
{

//////////////////////////////////////////////////////////////////////////
// Construction
//////////////////////////////////////////////////////////////////////////

  ** Create "/db?sel=id1,id2,..." sni from multiple refs.
  ** If norm is true, relativize ids via UiSpace if available.
  ** More than 8 ids will spill to the `$a` key (e.g. "?sel=$a").
  static Sni fromIds(Ref[] ids, Bool norm := true)
  {
    if (ids.isEmpty) throw ArgErr("Empty ids")
    if (ids.size == 1) return fromId(ids.first, norm)
    if (norm) ids = ids.map |id->Ref| { normRef(id) }
    return fromStr("/db").setSel(ids)
  }

  ** Construct Sni from a Ref identity (reverse of id).
  ** If norm is true, relativize the ref via UiSpace if available.
  static Sni fromId(Ref id, Bool norm := true)
  {
    s := id.id
    if (s.startsWith("sni:"))
    {
      i := s.index(":", 4)
      provider := s[4..<i]
      tail := Ref.tildeDecode(s, i + 1)
      return fromStr("/$provider/$tail")
    }
    if (norm) s = normRef(id).id
    return fromStr("/db/${s}")
  }

  ** Coerce object to Sni instance
  @NoDoc static Sni? coerce(Obj? obj)
  {
    if (obj == null) return null
    if (obj is Sni) return obj
    return Sni.fromStr(obj.toStr)
  }

  ** Parse from string formatted as "/provider/tail?params#frag",
  ** or a relative sni formatted as "?params#frag"
  static new fromStr(Str s, Bool checked := true)
  {
    try
    {
      return parse(s)
    }
    catch (Err e)
    {
      if (checked) throw ParseErr("Sni: $s")
      return null
    }
  }

  private static Sni parse(Str s)
  {
    len := s.size
    if (len == 0) throw Err()

    // parse char by char thru sections:
    //   /provider/tail?params#frag
    provider := ""
    tail := Str[,]
    params := emptyParams
    Str? frag := null
    section := 0  // 0=provider, 1=tail, 2=paramKey, 3=paramVal, 4=frag
    switch (s[0])
    {
      case '/': section = 0
      case '?': section = 2
      case '#': section = 4
      default:  throw Err()
    }
    seg := StrBuf()
    paramKey := ""
    isDir := false
    isRaw := false  // may have text that is not escaped as we write it
    for (i := 1; i < len; ++i)
    {
      ch := s[i]
      if (ch == '\\')
      {
        if (section == 0 || i+1 >= len) throw Err()
        seg.addChar(ch).addChar(s[++i])
        isRaw = true
        continue
      }
      if (ch == '\$') isRaw = true
      switch (section)
      {
        // provider
        case 0:
          if (ch == '/') { provider = seg.toStr; seg.clear; section = 1 }
          else if (ch == '?') { provider = seg.toStr; seg.clear; section = 2 }
          else if (ch == '#') { provider = seg.toStr; seg.clear; section = 4 }
          else seg.addChar(ch)

        // tail segments
        case 1:
          if (ch == '/') { str := seg.toStr; if (str.isEmpty) isRaw = true; else tail.add(str); seg.clear }
          else if (ch == '?') { str := seg.toStr; if (str.isEmpty) isDir = true; else tail.add(str); seg.clear; section = 2 }
          else if (ch == '#') { str := seg.toStr; if (str.isEmpty) isDir = true; else tail.add(str); seg.clear; section = 4 }
          else seg.addChar(ch)

        // param key
        case 2:
          if (ch == '=') { paramKey = seg.toStr; seg.clear; section = 3 }
          else if (ch == '#') { seg.clear; section = 4; isRaw = true }
          else if (ch == '&') { seg.clear; isRaw = true }  // key with no value
          else seg.addChar(ch)

        // param value
        case 3:
          if (ch == '&')
          {
            if (params.isEmpty) params = Str:Str[:] { ordered = true }
            params[paramKey] = seg.toStr; seg.clear; section = 2
          }
          else if (ch == '#')
          {
            if (params.isEmpty) params = Str:Str[:] { ordered = true }
            params[paramKey] = seg.toStr; seg.clear; section = 4
          }
          else seg.addChar(ch)

        // frag
        case 4:
          seg.addChar(ch)
      }
    }

    // flush last segment
    switch (section)
    {
      case 0: provider = seg.toStr
      case 1:
        str := seg.toStr
        if (!str.isEmpty) tail.add(str)
        else isDir = true
      case 2: isRaw = true
      case 3:
        if (params.isEmpty) params = Str:Str[:] { ordered = true }
        params[paramKey] = seg.toStr
      case 4:
        str := seg.toStr
        if (str.isEmpty) isRaw = true; else frag = str
    }

    // a relative sni must have something to add
    if (s[0] != '/' && params.isEmpty && frag == null) throw Err()

    // a Uri would read this as a host
    if (provider.isEmpty && (!tail.isEmpty || isDir)) throw Err()

    if (!isRaw) return makeFields(s, provider, tail, params, isDir, frag)

    // write it again so that the same sni always has the same string
    norm := Str:Str[:] { ordered = true }
    params.each |v, k| { norm[escapeKey(Uri.unescapeToken(k))] = isSpillVal(v) ? v : escapeVal(unescapeVal(v)) }
    return makeFields(s, provider, tail, params, isDir, frag)
      .rebuild(tail.map |x->Str| { Uri.unescapeToken(x) }, norm, isDir, frag == null ? null : Uri.unescapeToken(frag))
  }

  private new makeFields(Str str, Str provider, Str[] tail, Str:Str params, Bool isDir, Str? frag, Dict spills := Etc.dict0)
  {
    this.str      = str
    this.isRel    = str.isEmpty || str[0] != '/'
    this.provider = provider
    this.tail     = tail
    this.params   = params
    this.isDir    = isDir
    this.frag     = frag
    this.spills   = spills
  }

  ** Return copy with the given spills Dict attached.  Used by [decode].
  private Sni withSpills(Dict spills)
  {
    if (spills.isEmpty) return this
    return makeFields(str, provider, tail, params, isDir, frag, spills)
  }

  ** The tail and frag are text, but the params are as in the string
  private Sni rebuild(Str[] tail, Str:Str params, Bool dir := this.isDir, Str? frag := this.frag)
  {
    if (isRel && (!tail.isEmpty || dir)) throw UnsupportedErr("Relative sni: $str")
    s := StrBuf()
    if (!isRel) s.addChar('/')
    if (!provider.isEmpty)
    {
      s.add(provider)
    }
    tail.each |seg| { s.addChar('/').add(escapeSeg(seg)) }
    if (dir) s.addChar('/')
    if (!params.isEmpty)
    {
      i := 0
      params.each |v, k|
      {
        s.addChar(i++ == 0 ? '?' : '&')
        s.add(k).addChar('=').add(v)
      }
    }
    if (frag != null) s.addChar('#').add(escapeFrag(frag))
    return makeFields(s.toStr, provider, tail, params, dir, frag, spills)
  }

  private static Ref normRef(Ref id)
  {
    PiEnv.cur.normRef(id)
  }

  ** Empty params constant
  private static const Str:Str emptyParams := Str:Str[:]  { ordered = true }.toImmutable

  ** Sanity check for gluing together ids
  @NoDoc static const Int maxSize := 2000

  ** Max number of refs to inline in tail before spilling to the spills map
  @NoDoc static const Int maxInlineRefs := 8

  ** Create a temporary Sni with auto-incrementing counter
  @NoDoc static Sni makeTemp() { fromStr("/temp/" + tempCounter.getAndIncrement) }
  private static const AtomicInt tempCounter := AtomicInt()

  ** Home root "/"
  static const Sni home := fromStr("/")

  ** Default is same as [home]
  static Sni defVal() { home }

//////////////////////////////////////////////////////////////////////////
// Identity
//////////////////////////////////////////////////////////////////////////

  ** Full string representation.  This is the URL form which carries spill
  ** placeholders such as "$0" but not the spilled values themselves.  Use
  ** [encode]/`decode` to round-trip the full state including spills.
  override Str toStr() { str }
  private const Str str

  ** Spilled values keyed by spill key "a", "b", "c"...  These are the typed
  ** values (e.g. `Ref[]`) referenced by "$key" placeholders in the string
  ** (so "$a" maps to `spills->a`).  Keys are valid tag names.  Empty Dict if
  ** no values spilled.  See [encode].
  const Dict spills

  ** Equality based on string and spills.  Spill keys must match exactly.
  ** For string-only comparison use `a.toStr == b.toStr`.
  override Bool equals(Obj? that)
  {
    x := that as Sni
    if (x == null || str != x.str) return false
    return Etc.dictEq(spills, x.spills)
  }

  ** Hash code based on string
  override Int hash() { str.hash }

  ** Provider is the first path segment identifying the subject provider.
  ** Empty string only for root "/".
  **
  **     /db/ph::Equip/abc-123 => "db"
  **     /files/lib/doc.xeto/Specs.md => "file"
  const Str provider

  ** Tail as list of path segments after the provider.  Each segment
  ** is the text without escapes.
  ** Returns empty list if no tail.
  **
  **     /db/ph::Equip/abc-123 => ["ph::Equip", "abc-123"]
  **     /files/lib/doc.xeto/Specs.md => ["lib", "doc.xeto", "Specs.md"]
  const Str[] tail

  ** Tail as the full string after the provider, with its escapes.
  ** Returns empty string if no tail.
  **
  **     /db/ph::Equip/abc-123 => "ph::Equip/abc-123"
  **     /files/lib/doc.xeto/Specs.md => "lib/doc.xeto/Specs.md"
  Str tailStr()
  {
    s := StrBuf()
    tail.each |seg, i| { if (i > 0) s.addChar('/'); s.add(escapeSeg(seg)) }
    if (isDir) s.addChar('/')
    return s.toStr
  }

  ** Tail as the uri of a file that starts with a slash.  Raise an
  ** `sys::UnresolvedErr` if a segment is not a file name, so that a name
  ** never reaches some other dir.
  @NoDoc Uri tailUri()
  {
    s := StrBuf()
    tail.each |seg|
    {
      if (isDots(seg) || seg.any |c| { c == '/' || c == '\\' }) throw UnresolvedErr("Invalid file name: $str")
      s.addChar('/').add(escapeSeg(seg))
    }
    if (isDir || tail.isEmpty) s.addChar('/')
    return s.toStr.toUri
  }

  ** Is this a relative sni, which has only params, a fragment or
  ** both.  See `plus`.
  const Bool isRel

  ** Is the path a directory (ends with trailing slash)
  @NoDoc const Bool isDir

  ** Is this a temporary Sni
  @NoDoc Bool isTemp() { provider == "temp" }

  ** Last named part in path of tail or provider
  **
  **     /files/lib/doc.xeto/Specs.md => "Specs.md"
  Str name()
  {
    if (!tail.isEmpty) return tail.last
    return provider
  }

  ** Query parameters parsed as key-value map, with each key and value
  ** as in the string: escaped, or a "$key" spill placeholder.
  ** Use [get] for a value.  Returns empty map if no params.
  const Str:Str params

  ** Get a single param value by name, or null if not present.  The
  ** value is unescaped; a spilled param is its "$key" placeholder.
  @Operator Str? get(Str name)
  {
    s := params[escapeKey(name)]
    return s == null || isSpillVal(s) ? s : unescapeVal(s)
  }

  ** Get the "view" parameter
  Str? view() { get("view") }

  ** Selection ids parsed from the "sel" param, or null if not present.
  ** A selection is a view of its base collection, never identity - see
  ** [id].  Returns null if the param was spilled and the spill values
  ** are not available (string-only reparse).  See [setSel].
  Ref[]? sel()
  {
    s := get("sel")
    if (s == null) return null
    if (isSpill("sel")) return spill("sel") as Ref[]
    acc := Ref[,]
    s.split(',').each |x| { acc.add(Ref(x)) }
    return acc
  }

  ** Fragment identifier for location within the subject, as the text
  ** without escapes.  Null if no fragment.
  **
  **     /files/lib.xeto#L10 => "L10"
  **     /files/lib.xeto#L10,5-L20,3 => "L10,5-L20,3"
  const Str? frag

  ** Parse fragment as start location, or null if no fragment.
  ** Returns FileLoc with line and optional column.
  **
  **     #L10 => FileLoc("", 10)
  **     #L10,5 => FileLoc("", 10, 5)
  **     #L10,5-L20,3 => FileLoc("", 10, 5)
  FileLoc? loc()
  {
    if (frag == null) return null
    return parseLoc(frag, 0)
  }

  ** Parse fragment as end location for a range, or null if no range.
  ** Returns FileLoc with line and optional column.
  **
  **     #L10 => null
  **     #L10-L20 => FileLoc("", 20)
  **     #L10,5-L20,3 => FileLoc("", 20, 3)
  FileLoc? locEnd()
  {
    if (frag == null) return null
    dash := frag.index("-")
    if (dash == null) return null
    return parseLoc(frag, dash+1)
  }

  private static FileLoc? parseLoc(Str frag, Int off)
  {
    if (off >= frag.size || frag[off] != 'L') return null
    comma := frag.index(",", off)
    dash := frag.index("-", off+1)
    lineEnd := comma ?: (dash ?: frag.size)
    line := frag[off+1..<lineEnd].toInt(10, false)
    if (line == null) return null
    Int col := 0
    if (comma != null && (dash == null || comma < dash))
    {
      colEnd := dash ?: frag.size
      c := frag[comma+1..<colEnd].toInt(10, false)
      if (c == null) return null
      col = c
    }
    return FileLoc("", line, col)
  }

  ** Get Ref identity for this Sni.
  ** For /db/{id} where id is a valid bare Ref, returns Ref(id).
  ** For all others returns sni:{provider}:{tail-encoded}.
  ** Params and fragment are never part of identity, so a relative
  ** sni has none.
  once Ref id()
  {
    if (isRel) throw UnsupportedErr("Relative sni: $str")
    if (provider == "db" && tail.size == 1 && Ref.isId(tail[0]))
      return Ref(tail[0])
    buf := StrBuf(str.size+16)
    buf.add("sni:").add(provider).addChar(':')
    tail.each |seg, i| { if (i > 0) buf.add("~2f"); Ref.tildeEncode(buf, escapeSeg(seg)) }
    return Ref(buf.toStr)
  }

  ** Convert to a URI.  The string of the sni is the string of the uri,
  ** so the reverse is `fromStr` of its `toStr`.
  Uri toUri() { str.toUri }

  ** To item
  Item toItem(Obj? text := null, Icon? icon := null, Dict? meta := null)
  {
    MItem(this, Text.fromData(text ?: this.name), icon, Etc.dictSet(meta, "sni", this))
  }

//////////////////////////////////////////////////////////////////////////
// State Encoding
//////////////////////////////////////////////////////////////////////////

  ** Encode the full view state -- string plus spilled values -- to a Dict for
  ** history state, server requests, and favorites.  The `sni` tag holds the
  ** string (with "$key" placeholders); the `spills` tag holds the spilled
  ** values when present.  Reverse with [decode].
  Dict encode()
  {
    if (spills.isEmpty) return Etc.dict1("sni", str)
    return Etc.dict2("sni", str, "spills", spills)
  }

  ** Decode the full view state from a Dict produced by [encode].
  static Sni decode(Dict d)
  {
    sni := fromStr(d->sni)
    spills := d["spills"] as Dict
    if (spills == null || spills.isEmpty) return sni
    return sni.withSpills(spills)
  }

//////////////////////////////////////////////////////////////////////////
// Builders
//////////////////////////////////////////////////////////////////////////

  ** Add a relative sni to this one: its params are set over the
  ** params of this sni, and its fragment replaces the fragment if it
  ** has one.  An absolute sni is returned as it is.
  **
  **     /db/abc + ?view=table        => /db/abc?view=table
  **     /db/abc?view=chart#L1 + ?view=table&x=1  => /db/abc?view=table&x=1#L1
  **     /db/abc + /db/xyz            => /db/xyz
  @Operator Sni plus(Sni that)
  {
    if (!that.isRel) return that
    return rebuild(tail, that.params.isEmpty ? params : params.dup.setAll(that.params), isDir, that.frag ?: frag)
  }

  ** Return new Sni with the given param set.  The value is escaped,
  ** so it may have any character.  If val is null, the param is
  ** removed.  Returns this if unchanged.  A value the param spilled
  ** is removed.
  Sni set(Str name, Str? val) { setRaw(name, val == null ? null : escapeVal(val)) }

  ** Set a param to its text in the uri
  private Sni setRaw(Str name, Str? val)
  {
    name = escapeKey(name)
    cur := params[name]
    if (cur == val) return this
    newParams := params.dup
    if (val != null) newParams[name] = val
    else newParams.remove(name)
    sni := rebuild(tail, newParams)
    return isSpillVal(cur) ? sni.replaceSpills(Etc.dictRemove(spills, cur[1..-1])) : sni
  }

  ** Is the param a "$key" spill placeholder
  Bool isSpill(Str name) { isSpillVal(params[escapeKey(name)]) }

  ** Value of a param that was spilled, or null if the param is not
  ** spilled or its value is not available (string-only reparse)
  Obj? spill(Str name) { isSpill(name) ? spills[get(name)[1..-1]] : null }

  ** Return new Sni with the param set to a "$key" placeholder and
  ** the value in [spills]
  Sni setSpill(Str name, Obj val)
  {
    sni := set(name, null)
    key := spillKey(sni.spills)
    return sni.setRaw(name, "\$$key").replaceSpills(Etc.dictSet(sni.spills, key, val.toImmutable))
  }

  ** Escape a path segment
  private static Str escapeSeg(Str s)
  {
    if (s.isEmpty) throw ArgErr("Empty name")
    return escape(s, segChars)
  }

  ** A Uri resolves "." and "..", so neither can be a name
  private static Str checkName(Str s)
  {
    if (isDots(s)) throw ArgErr("Invalid name: $s")
    return s
  }

  private static Bool isDots(Str s) { s == "." || s == ".." }

  private static Str escapeKey(Str s) { escape(s, queryChars) }

  ** Escape a param value.  A "$" at the start is doubled, since "$key"
  ** is a spill placeholder.
  private static Str escapeVal(Str s)
  {
    x := escape(s, queryChars)
    return x.startsWith("\$") ? "\$" + x : x
  }

  ** Reverse of `escapeVal`
  private static Str unescapeVal(Str s)
  {
    Uri.unescapeToken(s.startsWith("\$\$") ? s[1..-1] : s)
  }

  private static Str escapeFrag(Str s) { escape(s, fragChars) }

  ** Put a backslash before each of the given characters.  These are
  ** only the characters that end a section, so most text has no
  ** escapes.  The reverse is `sys::Uri.unescapeToken`.
  private static Str escape(Str s, Str chars)
  {
    if (!s.any |c| { chars.containsChar(c) }) return s
    buf := StrBuf(s.size+8)
    s.each |c| { if (chars.containsChar(c)) buf.addChar('\\'); buf.addChar(c) }
    return buf.toStr
  }

  private static const Str segChars   := "\\/?#"
  private static const Str queryChars := "\\&=;#"
  private static const Str fragChars  := "\\"

  ** Is the param value in the string a "$key" spill placeholder
  private static Bool isSpillVal(Str? s)
  {
    s != null && s.size > 1 && s[0] == '$' && s[1].isAlphaNum
  }

  ** Set view name
  Sni setView(Str viewName)
  {
    set("view", viewName)
  }

  ** Return new Sni with the "sel" param set to the given selection ids,
  ** or removed if null.  More than 8 ids spill to a "$key" placeholder
  ** carried by the [spills] Dict.  See [sel].
  Sni setSel(Ref[]? ids)
  {
    if (ids == null) return set("sel", null)
    if (ids.size > maxInlineRefs) return setSpill("sel", ids)
    return set("sel", ids.join(",") |id| { id.id })
  }

  ** Return copy with the given spills Dict, or this if unchanged
  private Sni replaceSpills(Dict newSpills)
  {
    if (Etc.dictEq(spills, newSpills)) return this
    return makeFields(str, provider, tail, params, isDir, frag, newSpills)
  }

  ** First unused spill key "a" to "z"
  private static Str spillKey(Dict spills)
  {
    for (c := 'a'; c <= 'z'; ++c)
    {
      key := c.toChar
      if (spills.missing(key)) return key
    }
    throw ArgErr("Too many spills")
  }

  ** Append a name to the tail path, dropping any params.  The name is
  ** escaped, so it may have any character.  It cannot be "." or "..".
  **
  **     /dev/a/b?view=xxx plusName("c.txt") => /dev/a/b/c.txt
  Sni plusName(Str name)
  {
    rebuild(tail.dup.add(checkName(name)), emptyParams, false)
  }

  ** Parent container, dropping any params and frag.  The parent of
  ** a provider is home, and home has no parent.  Return null if there
  ** is no parent.
  **
  **     /dev/a/b.txt?view=xxx parent => /dev/a/
  **     /dev/a/b/ parent => /dev/a/
  **     /dev parent => /
  Sni? parent()
  {
    if (tail.isEmpty) return provider.isEmpty ? null : home
    return rebuild(tail[0..-2], emptyParams, true, null)
  }

  ** Append a trailing slash, dropping any params
  **
  **     /dev/a/b?view=xxx plusSlash => /dev/a/b/
  Sni plusSlash()
  {
    if (params.isEmpty && isDir) return this
    return rebuild(tail, emptyParams, true)
  }

  ** Return new Sni with given tail.  Each segment is escaped.
  Sni setTail(Str[] tail)
  {
    tail.each |x| { checkName(x) }
    return rebuild(tail, params)
  }

  ** Return new Sni with given params, escaped as in `params`.  Use
  ** `set` for a value that is text.
  Sni setParams([Str:Str]? params)
  {
    rebuild(tail, params ?: emptyParams)
  }

  ** Return new Sni with given fragment, or remove if null or empty.  The
  ** fragment is escaped.
  Sni setFrag(Str? frag)
  {
    if (frag == "") frag = null
    if (this.frag == frag) return this
    return rebuild(tail, params, isDir, frag)
  }

  ** Return new Sni with fragment set to given line and optional column.
  @NoDoc Sni setLine(Int line, Int col := 0)
  {
    if (col <= 0) return setFrag("L$line")
    return setFrag("L$line,$col")
  }

  ** Return Sni with fragment stripped.  Returns this if no fragment.
  Sni noFrag()
  {
    if (frag == null) return this
    return rebuild(tail, params, isDir, null)
  }

  ** Return Sni with params and fragment stripped.  Returns this if
  ** it has neither.
  Sni pathOnly()
  {
    if (frag == null && params.isEmpty) return this
    return makeFields(rebuild(tail, emptyParams, isDir, null).str, provider, tail, emptyParams, isDir, null)
  }

  ** Equality ignoring fragment
  Bool equalsIgnoreFrag(Sni that)
  {
    if (frag == null && that.frag == null) return str == that.str
    a := noFragSize
    if (a != that.noFragSize) return false
    for (i := 0; i < a; ++i) if (str[i] != that.str[i]) return false
    return true
  }

  ** Size of the string up to the fragment
  private Int noFragSize() { frag == null ? str.size : str.size - escapeFrag(frag).size - 1 }

}


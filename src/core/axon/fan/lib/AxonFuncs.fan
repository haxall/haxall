//
// Copyright (c) 2016, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   04 Sep 2009  Brian Frank  Creation
//   01 Jan 2016  Brian Frank  Refactor for axon pod
//

using util
using xeto
using haystack

**
** Axon library functions
**
@NoDoc @Js @Gen
const class AxonFuncs
{

//////////////////////////////////////////////////////////////////////////
// Collections
//////////////////////////////////////////////////////////////////////////

  ** Return if two values are equivalent.  Unlike the standard `==` operator
  ** this function will compare the contents of collection values such
  ** as lists, dicts, and grids.  For non-collection values, the result
  ** is the same as the `==` operator.  This function does not work with
  ** lazy grids such as hisRead result.
  @Api @Axon static Obj? _equals(Obj? a, Obj? b) { Etc.eq(a, b) }

  ** Return if a collection is empty: str, list, dict, or grid
  @Api @Axon static Obj? isEmpty(Obj? val)
  {
    if (val is Dict) return ((Dict)val).isEmpty
    if (val is Str)  return ((Str)val).isEmpty
    if (val is List) return ((List)val).isEmpty
    if (val is Grid) return ((Grid)val).isEmpty
    throw argTypeErr("isEmpty", "val", "Dict, Str, List, or Grid", val)
  }

  ** Return number of items in str, list, or grid
  @Api @Axon static Number size(Obj? val)
  {
    if (val is List) return Number(((List)val).size)
    if (val is Grid) return Number(((Grid)val).size)
    if (val is Str)  return Number(((Str)val).size)
    throw argTypeErr("size", "val", "List, Grid, or Str", val)
  }

  ** Get an item from a collection:
  **   - str(num): get character at index as int (same semantics as Fantom)
  **   - str(range): get string slice (same semantics as Fantom)
  **   - list(num): get item at given index (same semantics as Fantom)
  **   - list(range): get list slice at given index (same semantics as Fantom)
  **   - dict(key): get item with given key or return null
  **   - comp(key): get slot with given key or return null
  **   - grid(num): get row at given index
  **   - grid(range): [fan.haystack::Grid.getRange]
  **
  ** The get function maybe be accessed using the `[]` shortcut operator:
  **
  **      list[3]  >>  list.get(3)
  **
  ** See [hx.doc.haxall::AxonLang#get-and-trap-operators].
  @Api @Axon static Obj? get(Obj val, Obj key)
  {
    if (val is Dict) return ((Dict)val).get(key)
    if (val is List)
    {
      if (key is ObjRange) return ((List)val).getRange(((ObjRange)key).toIntRange)
      return ((List)val).get(toIndex("get", key, "Number or Range"))
    }
    if (val is Grid)
    {
      if (key is ObjRange) return ((Grid)val).getRange(((ObjRange)key).toIntRange)
      return ((Grid)val).get(toIndex("get", key, "Number or Range"))
    }
    if (val is Str)
    {
      if (key is ObjRange) return ((Str)val).getRange(((ObjRange)key).toIntRange)
      return Number.makeInt(((Str)val).get(toIndex("get", key, "Number or Range")))
    }
    if (val is Comp) return ((Comp)val).get(key)
    throw argTypeErr("get", "val", "Dict, List, Grid, Str, or Comp", val)
  }

  ** Get an item from a str, list, or grid safely when an index is out of bounds:
  **   - str(num): get a character at index or null if index invalid
  **   - str(range): get safe slice or "" if entire range invalid
  **   - list(num): get item at given index or null is index invalid
  **   - list(range): get list slice with safe index
  **   - grid(num): get row at given index or null if index invalid
  **   - grid(range): [fan.haystack::Grid.getRange] with safe range
  @Api @Axon static Obj? getSafe(Obj? val, Obj? key)
  {
    // key must be int or range
    Range? range := null
    Int index := 0
    if (key is Number)
      index = ((Number)key).toInt
    else
      range = (key as ObjRange ?: throw argTypeErr("getSafe", "key", "Number or Range", key)).toIntRange

    // process based on list, grid, or str
    if (val is List)
    {
      x := (List)val
      return range == null ? x.getSafe(index) : x.getRange(toSafeRange(x.size, range))
    }
    else if (val is Grid)
    {
      x := (Grid)val
      return range == null ? x.getSafe(index) : x.getRange(toSafeRange(x.size, range))
    }
    else if (val is Str)
    {
      x := (Str)val
      if (range != null) return x.getRange(toSafeRange(x.size, range))
      char := x.getSafe(index)
      return char <= 0 ? null : Number.makeInt(char)
    }
    else throw argTypeErr("getSafe", "val", "List, Grid, or Str", val)
  }

  private static Range toSafeRange(Int size, Range r)
  {
    s := r.start; if (s < 0) s = size + s
    e := r.end;   if (e < 0) e = size + e
    if (s >= size || e < 0) return 0..<0
    if (s < 0) s = 0
    if (e >= size) e = size-1
    return s..e
  }

  ** Get the first item from an ordered collection or return null
  ** if the collection is empty:
  **   - list: item at index 0
  **   - grid: first frow
  **   - stream: first item; see [hx.doc.haxall::Streams#first]
  @Api @Axon static Obj? first(Obj? val)
  {
    if (val is MStream) return FirstStream(val).run
    if (val is List) return ((List)val).first
    if (val is Grid) return ((Grid)val).first
    throw argTypeErr("first", "val", "Stream, List, or Grid", val)
  }

  ** Get the last item from an ordered collection or return null
  ** if the collection is empty:
  **   - list: item at index -1
  **   - grid: item at index -1
  **   - stream: last item; see [hx.doc.haxall::Streams#last]
  @Api @Axon static Obj? last(Obj? val)
  {
    if (val is MStream) return LastStream(val).run
    if (val is List) return ((List)val).last
    if (val is Grid) return ((Grid)val).last
    throw argTypeErr("last", "val", "Stream, List, or Grid", val)
  }

  ** If val is a Grid return if it has the given column name.
  ** If val is a Dict/Comp return if the given name is mapped to a non-null value.
  @Api @Axon static Obj? has(Obj? val, Str name)
  {
    if (val is Dict) return ((Dict)val).has(name)
    if (val is Comp) return ((Comp)val).has(name)
    if (val is Grid) return ((Grid)val).has(name)
    throw argTypeErr("has", "val", "Dict, Comp, or Grid", val)
  }

  ** If val is a Grid return if it does not have given column name.
  ** If val is a Dict/Comp, return if the given name is not mapped to a non-null value.
  @Api @Axon static Obj? missing(Obj? val, Str name)
  {
    if (val is Dict) return ((Dict)val).missing(name)
    if (val is Comp) return ((Comp)val).missing(name)
    if (val is Grid) return ((Grid)val).missing(name)
    throw argTypeErr("missing", "val", "Dict, Comp, or Grid", val)
  }

  ** Return the first match of `x` in `val` searching forward, starting
  ** at the specified offset index.  A negative offset may be used to
  ** access from the end of string.  Return null if no occurences are found:
  **  - if `val` is Str, then `x` is substring.
  **  - if `val` is List, then `x` is item to search.
  @Api @Axon static Obj? index(Obj val, Obj x, Number offset := Number.zero)
  {
    if (val is Str)  { r := ((Str)val).index(toSubStr("index", x), offset.toInt);  return r == null ? null : Number.makeInt(r) }
    if (val is List) { r := ((List)val).index(x, offset.toInt); return r == null ? null : Number.makeInt(r) }
    throw argTypeErr("index", "val", "Str or List", val)
  }

  ** Return the last match of `x` in `val` searching backward, starting
  ** at the specified offset index.  A negative offset may be used to
  ** access from the end of string.  Return null if no occurences are found:
  **  - if `val` is Str, then `x` is substring.
  **  - if `val` is List, then `x` is item to search.
  @Api @Axon static Obj? indexr(Obj val, Obj x, Number offset := Number.negOne)
  {
    if (val is Str)  { r := ((Str)val).indexr(toSubStr("indexr", x), offset.toInt);  return r == null ? null : Number.makeInt(r) }
    if (val is List) { r := ((List)val).indexr(x, offset.toInt); return r == null ? null : Number.makeInt(r) }
    throw argTypeErr("indexr", "val", "Str or List", val)
  }

  ** Return if `val` contains `x`:
  **  - if `val` is Str, then `x` is substring.
  **  - if `val` is List, then `x` is item to search.
  **  - if `val` is Range, then is `x` inside the range inclusively
  **  - if `val` is DateSpan, then is `x` a date in the span
  @Api @Axon static Bool contains(Obj val, Obj? x)
  {
    if (val is Str)  return ((Str)val).contains(toSubStr("contains", x))
    if (val is List) return ((Obj?[])val).contains(x)
    if (val is ObjRange) return ((ObjRange)val).contains(x)
    if (val is DateSpan) return ((DateSpan)val).contains(x)
    throw argTypeErr("contains", "val", "Str, List, Range, or DateSpan", val)
  }

  ** Substring arg x for index, indexr, contains on a str
  private static Str toSubStr(Str func, Obj? x) { x as Str ?: throw argTypeErr(func, "x", "Str", x) }

  ** Add item to the end of a list and return a new list.
  @Api @Axon static Obj? add(Obj? val, Obj? item)
  {
    if (val is List) return mutList(val).add(item)
    throw argTypeErr("add", "val", "List", val)
  }

  ** Add all the items to the end of a list and return a new list.
  @Api @Axon static Obj? addAll(Obj? val, Obj? items)
  {
    if (val is List) return mutList(val).addAll(items as List ?: throw argTypeErr("addAll", "items", "List", items))
    throw argTypeErr("addAll", "val", "List", val)
  }

  ** Set a collection item and return a new collection.
  **  - List: set item by index key
  **  - Dict: set item by key name (if val is null, it is a remove)
  **  - Comp: set slot by name (if val is null, it is a remove)
  @Api @Axon static Obj? set(Obj? val, Obj? key, Obj? item)
  {
    if (val is List) return mutList(val).set(toIndex("set", key), item)
    if (val is Dict) return Etc.dictSet(val, key as Str ?: throw argTypeErr("set", "key", "Str", key), item)
    if (val is Comp) return ((Comp)val).set(key, item)
    throw argTypeErr("set", "val", "List, Dict, or Comp", val)
  }

  ** Merge two Dicts together and return a new Dict.  Any tags
  ** in `b` are added to `a`.  If `b` defines a tag already
  ** in `a`, then it is overwritten by `b`.  If a tag in `b` is
  ** mapped to `None.val`, then that tag is removed from the
  ** result.
  @Api @Axon static Obj? merge(Obj? a, Obj? b)
  {
    if (b != null && b isnot Dict) throw argTypeErr("merge", "b", "Dict", b)
    return Etc.dictMerge(a as Dict ?: throw argTypeErr("merge", "a", "Dict", a), b)
  }

  ** Insert an item into a list at the given index and return a new list.
  @Api @Axon static Obj? insert(Obj? val, Number index, Obj? item)
  {
    if (val is List) return mutList(val).insert(index.toInt, item)
    throw argTypeErr("insert", "val", "List", val)
  }

  ** Insert a list of items at the given index and return a new list.
  @Api @Axon static Obj? insertAll(Obj? val, Number index, Obj? items)
  {
    if (val is List) return mutList(val).insertAll(index.toInt, items as List ?: throw argTypeErr("insertAll", "items", "List", items))
    throw argTypeErr("insertAll", "val", "List", val)
  }

  ** Remove an item from a collection and return a new collection.
  **  - List: key is index to remove at
  **  - Dict: key is tag name
  @Api @Axon static Obj? remove(Obj? val, Obj? key)
  {
    if (val is List) { list := ((List)val).dup; list.removeAt(toIndex("remove", key)); return list }
    if (val is Dict) return Etc.dictRemove(val, key as Str ?: throw argTypeErr("remove", "key", "Str", key))
    throw argTypeErr("remove", "val", "List or Dict", val)
  }

  private static Obj?[] mutList(Obj?[] list) { Obj?[,].addAll(list) }

  ** List index key arg
  private static Int toIndex(Str func, Obj? key, Str expect := "Number") { (key as Number ?: throw argTypeErr(func, "key", expect, key)).toInt }

  ** Create new stream from given collection:
  **   - Grid: stream the rows
  **   - List: stream the items
  **   - Range: stream inclusive range of integers
  ** See [hx.doc.haxall::Streams#stream].
  @Api @Axon static Obj stream(Obj? val)
  {
    if (val is Grid) return GridStream(val)
    if (val is List) return ListStream(val)
    if (val is ObjRange) return RangeStream(((ObjRange)val).toIntRange)
    throw argTypeErr("stream", "val", "Grid, List, or Range", val)
  }

  ** Create a new stream for the cell values of the given column.
  ** See [hx.doc.haxall::Streams#streamcol].
  @Api @Axon static Obj streamCol(Grid grid, Obj col)
  {
    GridColStream(grid, col as Col ?: grid.col(col.toStr))
  }

  ** Collect stream into a in-memory list or grid.
  ** See [hx.doc.haxall::Streams#collect].
  @Api @Axon static Obj collect(Obj? stream, Callable? to := null)
  {
    CollectStream(stream as MStream ?: throw argTypeErr("collect", "stream", "Stream", stream), to).run
  }

  ** Truncate to the first limit items:
  **   - list: first items as a list
  **   - grid: first rows as a grid with the same meta and cols
  **   - stream: see [hx.doc.haxall::Streams#limit]
  @Api @Axon static Obj limit(Obj? val, Number limit)
  {
    if (val is MStream) return LimitStream(val, limit.toInt)
    return slice("limit", val, 0, limit.toInt)
  }

  ** Skip the given number of items at the start:
  **   - list: rest of the items as a list
  **   - grid: rest of the rows as a grid with the same meta and cols
  **   - stream: see [hx.doc.haxall::Streams#skip]
  @Api @Axon static Obj skip(Obj? val, Number count)
  {
    c := count.toInt
    if (c <= 0) return val
    if (val is MStream) return SkipStream(val, c)
    return slice("skip", val, c, Int.maxVal)
  }

  ** Slice list items or grid rows start..<end clamped to its size
  private static Obj slice(Str func, Obj? val, Int start, Int end)
  {
    list := val as List
    grid := val as Grid
    if (list == null && grid == null) throw argTypeErr(func, "val", "List or Grid", val)
    size := list != null ? list.size : grid.size
    if (start <= 0 && end >= size) return val
    start = start.min(size)
    range := start..<end.min(size).max(start)
    return list != null ? list.getRange(range) : grid.getRange(range)
  }

  ** Sort a list or grid.
  **
  ** If sorting a list, the sorter should be a function
  ** that takes two list items and returns -1, 0, or 1 (typicaly
  ** done with the `<=>` operator.  If no sorter is passed, then
  ** the list is sorted by its natural ordering.
  **
  ** If sorting a grid, the sorter can be a column name
  ** or a function.  If a function, it should take two rows
  ** and return -1, 0, or 1.
  **
  ** Examples:
  **
  **     // sort string list
  **     ["bear", "cat", "apple"].sort
  **
  **     // sort string list by string size
  **     ["bear", "cat", "apple"].sort((a,b) => a.size <=> b.size)
  **
  **     // sort sites by area
  **     readAll(site).sort((a, b) => a->area <=> b->area)
  @Api @Axon static Obj? sort(Obj val, Obj? sorter := null)
  {
    AxonFuncsUtil.sort(val, sorter, true)
  }

  ** Sort a grid by row display name - see [fan.haystack::Grid.sortDis]
  **
  ** Examples:
  **
  **     // read all sites and sort by display name
  **     readAll(site).sortDis
  @Api @Axon static Obj? sortDis(Grid val) { val.sortDis }

  ** Reverse sort a list or grid.  This function works just
  ** like [sort()] except sorts in reverse.
  @Api @Axon static Obj? sortr(Obj val, Obj? sorter := null)
  {
    AxonFuncsUtil.sort(val, sorter, false)
  }

  ** Iterate the items of a collection:
  **   - Grid: iterate the rows as (row, index)
  **   - List: iterate the items as (value, index)
  **   - Dict: iterate the name/value pairs (value, name)
  **   - Str: iterate the characters as numbers (char, index)
  **   - Range: iterate the integer range (integer)
  **   - Stream: iterate items as (val); see [hx.doc.haxall::Streams#each]
  @Api @Axon static Obj? each(Obj val, Callable fn)
  {
    if (val is MStream) return EachStream(val, fn).run
    if (val is Grid) { ((Grid)val).each(toGridIterator(fn)); return null }
    if (val is Dict) { Etc.dictEach(val, toDictIterator(fn)); return null }
    if (val is List) { ((List)val).each(toListIterator(fn)); return null }
    if (val is Str)  { ((Str)val).each(toStrIterator(fn)); return null }
    if (val is ObjRange) { ((ObjRange)val).toIntRange.each(toRangeIterator(fn)); return null }
    throw argTypeErr("each", "val", "Stream, Grid, Dict, List, Str, or Range", val)
  }

  ** Iterate the items of a collection until the given function returns
  ** non-null.  Once non-null is returned, then break the iteration and
  ** return the resulting object.  Return null if the function returns null
  ** for every item.
  **   - Grid: iterate the rows as (row, index)
  **   - List: iterate the items as (val, index)
  **   - Dict: iterate the name/value pairs (val, name)
  **   - Str: iterate the characters as numbers (char, index)
  **   - Range: iterate the integer range (integer)
  **   - Stream: iterate items as (val); see [hx.doc.haxall::Streams#eachwhile]
  @Api @Axon static Obj? eachWhile(Obj val, Callable fn)
  {
    // keep dispatch in sync with Etc.eachWhile for Fantom callers
    if (val is MStream) return EachWhileStream(val, fn).run
    if (val is Grid) return ((Grid)val).eachWhile(toGridIterator(fn))
    if (val is Dict) return Etc.dictEachWhile(val, toDictIterator(fn))
    if (val is List) return ((List)val).eachWhile(toListIterator(fn))
    if (val is Str)  return ((Str)val).eachWhile(toStrIterator(fn))
    if (val is ObjRange) return ((ObjRange)val).toIntRange.eachWhile(toRangeIterator(fn))
    throw argTypeErr("eachWhile", "val", "Stream, Grid, Dict, List, Str, or Range", val)
  }

  ** Map list, dict, or grid by applying the given mapping function.
  **
  ** If mapping a list, the mapping should be a function
  ** that takes `(val)` or `(val, index)`.  It should return
  ** the new value for that index.
  **
  ** If mapping a dict, the mapping should be a function
  ** that takes `(val)` or `(val, name)`.  It should return
  ** the new value for that name.
  **
  ** If mapping a grid, the mapping function takes `(row)` or `(row,index)`
  ** and returns a new dictionary to use for the row.  The resulting
  ** grid shares the original's grid level meta.  Columns
  ** left intact share the old meta-data, new columns have no
  ** meta-data.  If the mapping function returns null, then that row
  ** is removed from the resulting grid (not mapped).
  **
  ** If mapping a range, then the mapping function takes `(integer)`, and
  ** returns a list for each mapped integer inte the range.
  **
  ** If mapping a stream, the mapping functions takes `(val)`.
  ** See [hx.doc.haxall::Streams#map].
  **
  ** Examples:
  **
  **      // create list adding ten to each number
  **      [1, 2, 3].map(v => v+10)   >>   [11, 12, 13]
  **
  **      // create new list that turns strings into uppercase
  **      ["ape", "bee", "cat"].map(upper)    // ["APE, "BEE", "CAT"]
  **
  **      // create dict adding ten to each value
  **      {a:1, b:2, c:3}.map(v => v+10)   >>   {a:11, b:12, c:13}
  **
  **      // create grid with just dis, area column
  **      readAll(site).map(s => {dis:s->dis, area:s->area})
  @Api @Axon static Obj? map(Obj val, Callable fn)
  {
    if (val is MStream) return MapStream(val, fn)
    if (val is Grid) return ((Grid)val).map(toGridIterator(fn))
    if (val is Dict) return Etc.dictMap(val, toDictIterator(fn))
    if (val is List) return ((List)val).map(toListIterator(fn))
    if (val is ObjRange) return ((ObjRange)val).toIntRange.map(toRangeIterator(fn))
    throw argTypeErr("map", "val", "Stream, Grid, Dict, List, or Range", val)
  }

  ** Map each item in a list or grid to zero or more new items
  ** as a flattened result.
  **
  ** If mapping a list, the mapping should be a function
  ** that takes `(val)` or `(val, index)`.  It should return
  ** the a list of zero or more new values.
  ** See [fan.sys::List.flatMap].
  **
  ** If mapping a grid, the mapping function takes `(row)` or `(row,index)`
  ** and returns a list of zero or more new Dict rows.
  ** See [fan.haystack::Grid.flatMap].
  **
  ** If mapping a stream, the mapping functions takes `(val)`.
  ** See [hx.doc.haxall::Streams#flatmap].
  **
  ** Examples:
  **
  **     [1, 2, 3].flatMap(v => [v, v+10])   >>  [1, 11, 2, 12, 3, 13]
  @Api @Axon static Obj? flatMap(Obj val, Callable fn)
  {
    if (val is MStream) return FlatMapStream(val, fn)
    if (val is Grid) return ((Grid)val).flatMap(toGridIterator(fn))
    if (val is List)
    {
      f := toListIterator(fn)
      return ((List)val).flatMap |v, i|
      {
        Obj? r := f(v, i)
        return r as List ?: throw fnReturnErr("flatMap", "List", r)
      }
    }
    throw argTypeErr("flatMap", "val", "Stream, Grid, or List", val)
  }

  ** Find the first matching item in a list or grid by
  ** applying the given filter function.  If no match
  ** is found return null.
  **
  ** If working with a list, the filter should be a function
  ** that takes `(val)` or `(val, index)`.  It should return
  ** true to match and return the item.
  **
  ** If working with a dict, the filter should be a function
  ** that takes `(val)` or `(val, name)`.  It should return
  ** true to match and return the item.
  **
  ** If working with a grid, the filter function takes `(row)`
  ** or `(row, index)` and returns true to match and return the row.
  **
  ** If working with a stream, the filter takes `(val)` and returns
  ** true to match.  See [hx.doc.haxall::Streams#find].
  **
  ** Examples:
  **
  **     // find first string longer than 3 chars
  **     ["ape", "bat", "charlie", "dingo"].find(x => x.size > 3)
  **
  **     // find first odd number
  **     [10, 4, 3, 7].find(isOdd)
  @Api @Axon static Obj? find(Obj val, Callable fn)
  {
    if (val is MStream) return FindStream(val, fn).run
    if (val is Grid) return ((Grid)val).find(toGridPredicate("find", fn))
    if (val is Dict) return Etc.dictFind(val, toDictPredicate("find", fn))
    if (val is List) return ((List)val).find(toListPredicate("find", fn))
    throw argTypeErr("find", "val", "Stream, Grid, Dict, or List", val)
  }

  ** Find the index of the first item in a list or grid that matches
  ** the given filter function or return null if no match.  The function
  ** takes `(val)` or `(val, index)` and returns true to match.
  ** Also see [find()].
  **
  ** Examples:
  **
  **     // index of first odd number
  **     [10, 4, 3, 7].findIndex(isOdd)  >>  2
  @Api @Axon static Obj? findIndex(Obj val, Callable fn)
  {
    if (val is Grid) { r := ((Grid)val).findIndex(toGridPredicate("findIndex", fn)); return r == null ? null : Number.makeInt(r) }
    if (val is List) { r := ((List)val).findIndex(toListPredicate("findIndex", fn)); return r == null ? null : Number.makeInt(r) }
    throw argTypeErr("findIndex", "val", "Grid or List", val)
  }

  ** Find all the items in a list, dict, or grid by applying
  ** the given filter function.  Also see [find()].
  **
  ** If working with a list, the filter should be a function
  ** that takes `(val)` or `(val, index)`.  It should return
  ** true to keep the item.
  **
  ** If working with a dict, the filter should be a function
  ** that takes `(val)` or `(val, name)`.  It should return
  ** the true to keep the name/value pair.
  **
  ** If working with a grid, the filter function takes `(row)`
  ** or `(row, index)` and returns true to keep the row.  The
  ** resulting grid shares the original's grid meta and columns.
  **
  ** If working with a stream, the filter takes `(val)` and returns
  ** true to match.  See [hx.doc.haxall::Streams#findall].
  **
  ** Examples:
  **
  **     // find all the strings longer than 3 chars
  **     ["ape", "bat", "charlie", "dingo"].findAll(x => x.size > 3)
  **
  **     // find even numbers
  **     [0, 1, 2, 3, 4].findAll(isEven)
  **
  **     // find all the sites greater than 10,000ft from grid
  **     readAll(site).findAll(s => s->area > 10_000ft²)
  @Api @Axon static Obj? findAll(Obj val, Callable fn)
  {
    if (val is MStream) return FindAllStream(val, fn)
    if (val is Grid) return ((Grid)val).findAll(toGridPredicate("findAll", fn))
    if (val is List) return ((List)val).findAll(toListPredicate("findAll", fn))
    if (val is Dict) return Etc.dictFindAll(val, toDictPredicate("findAll", fn))
    throw argTypeErr("findAll", "val", "Stream, Grid, List, or Dict", val)
  }

  ** Apply a [filter](doc.xeto::Filters) expression to a collection
  ** of dicts.  The collection value may be any of the following:
  **  - `Grid`: returns new grid with filtered rows
  **  - `Dict[]`: returns list of filtered dicts (nulls are filtered out)
  **  - `Col[]`: returns list of columns filtered by their meta
  **  - `Stream`: filters stream of Dicts - see [hx.doc.haxall::Streams#filter]
  **
  ** The filter parameter may one fo the following:
  **   - Axon expression which maps to a filter
  **   - Filter from [parseFilter()]
  **   - Filter from [parseSearch()]
  **
  ** Examples:
  **
  **     // apply to a list of dicts
  **     [{v:1}, {v:2}, {v:3}, {v:4}].filter(v >= 3)
  **
  **     // apply to a grid and return new grid with matching rows
  **     readAll(equip).filter(meter)
  **
  **     // apply to a list of columns
  **     read(ahu).toPoints.hisRead(yesterday).cols.filter(kind=="Bool")
  **
  **     // apply to a stream of dicts
  **     readAllStream(equip).filter(siteMeter and elec and meter).collect
  **
  **     // apply search filter
  **     readAll(equip).filter(parseSearch("RTU-1"))
  @Api @Axon static Obj filter(Expr val, Expr filterExpr)
  {
    cx := AxonContext.cur
    v := val.eval(cx)
    filter := filterExpr.evalToFilter(cx)

    if (v is Grid) return ((Grid)v).filter(filter, cx)

    if (v is MStream) return FilterStream(v, filter)

    list := v as Obj?[] ?: throw argTypeErr("filter", "val", "Grid, Stream, or List", v)
    return list.findAll |item|
    {
      if (item == null) return false
      if (item is Dict) return filter.matches(item, cx)
      if (item is Col) return filter.matches(((Col)item).meta, cx)
      throw argTypeErr("filter", "val", "List of Dict or Col", item)
    }
  }

  ** Return if all the items in a list, dict, or grid match the
  ** given test function.  If the collection is empty, then return
  ** true.
  **
  ** If working with a list, the function takes `(val)`
  ** or `(val, index)` and returns true or false.
  **
  ** If working with a dict, the function takes `(val)`
  ** or `(val, name)` and returns true or false.
  **
  ** If working with a grid, the function takes `(row)`
  ** or `(row, index)` and returns true or false.
  **
  ** If working with a string, the function takes `(char)`
  ** or `(char, index)` and returns true or false.
  **
  ** If working with a stream, then function takes `(val)`
  ** and returns true or false.  See [hx.doc.haxall::Streams#all].
  **
  ** Examples:
  **
  **     [1, 3, 5].all v => v.isOdd  >>  true
  **     [1, 3, 6].all(isOdd)        >>  false
  @Api @Axon static Obj? all(Obj val, Callable fn)
  {
    if (val is MStream) return AllStream(val, fn).run
    if (val is Grid) return ((Grid)val).all(toGridPredicate("all", fn))
    if (val is List) return ((List)val).all(toListPredicate("all", fn))
    if (val is Dict) return Etc.dictAll(val, toDictPredicate("all", fn))
    if (val is Str) return ((Str)val).all(toStrPredicate("all", fn))
    throw argTypeErr("all", "val", "Stream, Grid, List, Dict, or Str", val)
  }

  ** Return if any the items in a list, dict, or grid match the
  ** given test function.  If the collection is empty, then return
  ** false.
  **
  ** If working with a list, the function takes `(val)`
  ** or `(val, index)` and returns true or false.
  **
  ** If working with a dict, the function takes `(val)`
  ** or `(val, name)` and returns true or false.
  **
  ** If working with a grid, the function takes `(row)`
  ** or `(row, index)` and returns true or false.
  **
  ** If working with a string, the function takes `(char)`
  ** or `(char, index)` and returns true or false.
  **
  ** If working with a stream, then function takes `(val)`
  ** and returns true or false.  See [hx.doc.haxall::Streams#any].
  **
  ** Examples:
  **
  **     [1, 3, 5].any v => v.isOdd  >>  true
  **     [2, 4, 6].any(isOdd)        >>  false
  @Api @Axon static Obj? any(Obj val, Callable fn)
  {
    if (val is MStream) return AnyStream(val, fn).run
    if (val is Grid) return ((Grid)val).any(toGridPredicate("any", fn))
    if (val is List) return ((List)val).any(toListPredicate("any", fn))
    if (val is Dict) return Etc.dictAny(val, toDictPredicate("any", fn))
    if (val is Str) return ((Str)val).any(toStrPredicate("any", fn))
    throw argTypeErr("any", "val", "Stream, Grid, List, Dict, or Str", val)
  }

  ** Reduce a collection to a single value with the given reducer
  ** function.  The given function is called with each item in the
  ** collection along with a current *accumulation* value.  The accumation
  ** value is initialized to `init` for the first item, and for every
  ** subsequent item it is the result of the previous item.  Return
  ** the final accumulation value.  Also see [fold()] which is preferred
  ** if doing standard rollup such as sum or average.
  **
  ** If working with a list, the function takes `(acc, val, index)`
  ** and returns accumulation value
  **
  ** If working with a grid, the function takes `(acc, row, index)`
  ** and returns accumulation value
  **
  ** If working with a stream, then function takes `(acc, val)`
  ** and returns accumulation value  See [hx.doc.haxall::Streams#reduce].
  **
  ** Examples:
  **
  **     [2, 5, 3].reduce(0, (acc, val)=>acc+val)  >> 10
  **     [2, 5, 3].reduce(1, (acc, val)=>acc*val)  >> 30
  @Api @Axon
  static Obj? reduce(Obj val, Obj? init, Callable fn)
  {
    cx := AxonContext.cur
    if (val is MStream) return ReduceStream(val, init, fn).run
    if (val is Grid) val = ((Grid)val).toRows
    if (val is List) return ((List)val).reduce(init) |acc, item, index| { fn.call(cx, [acc, item, Number(index)]) }
    throw argTypeErr("reduce", "val", "Stream, Grid, or List", val)
  }

  ** Find the given item in a list, and move it to the given index.  All
  ** the other items are shifted accordingly.  Negative indexes may
  ** used to access an index from the end of the list.  If the item is
  ** not found then this is a no op.  Return new list.
  **
  ** Examples:
  **
  **     [10, 11, 12].moveTo(11, 0)  >>  [11, 10, 12]
  **     [10, 11, 12].moveTo(11, -1) >>  [10, 12, 11]
  @Api @Axon static Obj[] moveTo(Obj[] list, Obj? item, Number toIndex)
  {
    list.dup.moveTo(item, toIndex.toInt)
  }

  ** Return the unique items in a collection.  If val is a List
  ** then return [fan.sys::List.unique].  If val is a Grid then
  ** return [fan.haystack::Grid.unique] where key must be a column
  ** name or list of column names.
  **
  ** Examples:
  **
  **     [1, 1, 2, 2].unique                 >> [1, 2]
  **     grid.unique("geoState")             >> unique states
  **     grid.unique(["geoCity", geoState"]) >> city,state combos
  @Api @Axon static Obj? unique(Obj val, Obj? key := null)
  {
    if (val is List) return ((List)val).unique
    if (val is Grid)
    {
      if (key == null) throw ArgErr("unique key required for grid")
      return ((Grid)val).unique(key as Obj[] ?: [key])
    }
    throw argTypeErr("unique", "val", "List or Grid", val)
  }

  ** Flatten a list to a single level.  If given a list of
  ** grids, then flatten rows to a single grid.  Also see
  ** [fan.sys::List.flatten] and [fan.haystack::Etc.gridFlatten].
  **
  ** Examples:
  **
  **     // flatten a list of numbers
  **     [1, [2, 3], [4, [5, 6]]].flatten  >>  [1, 2, 3, 4, 5, 6]
  **
  **     // flatten a list of grids
  **     ["Carytown", "Gaithersburg"].map(n=>readAll(siteRef->dis==n)).flatten
  @Api @Axon static Obj flatten(List list)
  {
    if (list.isEmpty) return list
    if (list.of.fits(Grid#) || list.all |x| { x is Grid })
      return Etc.gridFlatten(list)
    else
      return list.flatten
  }

  ** Convert grid rows into a dict of name/val pairs.  The name/value
  ** pairs are derived from each row using the given functions.  The
  ** functions take `(row, index)`
  **
  ** Example:
  **
  **     // create dict of sites with dis:area pairs
  **     readAll(site).gridRowsToDict(s=>s.dis.toTagName, s=>s->area)
  @Api @Axon static Dict gridRowsToDict(Grid grid, Callable rowToKey, Callable rowToVal)
  {
    cx := AxonContext.cur
    map := Str:Obj?[:]
    args := [null, null]
    grid.each |row, i|
    {
      index := Number.makeInt(i)
      k := rowToKey.call(cx, args.set(0, row).set(1, index))
      key := k as Str ?: throw fnReturnErr("gridRowsToDict", "Str", k)
      val := rowToVal.call(cx, args.set(0, row).set(1, index))
      map[key] = val
    }
    return Etc.makeDict(map)
  }

  ** Convert grid columns into a dict of name/val pairs.  The name/val
  ** paris are derived from each column using the given functions.  The
  ** functions take `(col, index)`
  **
  ** Example:
  **
  **     // create dict of column name to column dis
  **     read(temp).hisRead(today).gridColsToDict(c=>c.name, c=>c.meta.dis)
  @Api @Axon static Dict gridColsToDict(Grid grid, Callable colToKey, Callable colToVal)
  {
    cx := AxonContext.cur
    map := Str:Obj?[:]
    args := [null, null]
    grid.cols.each |col, i|
    {
      index := Number.makeInt(i)
      k := colToKey.call(cx, args.set(0, col).set(1, index))
      key := k as Str ?: throw fnReturnErr("gridColsToDict", "Str", k)
      val := colToVal.call(cx, args.set(0, col).set(1, index))
      map[key] = val
    }
    return Etc.makeDict(map)
  }

  ** Given a grid return the types used in each column as a grid
  ** with the following:
  **   - `name`: string name of the column
  **   - `kind`: all the different value kinds in the column separated by "|"
  **   - `count`: total number of rows with column with a non-null value
  ** Also see [hx::readAllTagNames()].
  **
  ** Example:
  **
  **     readAll(site).gridColKinds
  @Api @Axon static Grid gridColKinds(Grid grid) { AxonFuncsUtil.gridColKinds(grid) }

  private static Func toGridIterator(Callable fn)
  {
    cx := AxonContext.cur
    args := [null, null]
    return |Obj? row, Int i->Obj?|
    {
      fn.call(cx, args.set(0, row).set(1, Number.makeInt(i)))
    }
  }

  private static Func toDictIterator(Callable fn)
  {
    cx := AxonContext.cur
    args := [null, null]
    return |Obj? v, Obj? k->Obj?|
    {
      fn.call(cx, args.set(0, v).set(1, k))
    }
  }

  private static Func toListIterator(Callable fn)
  {
    cx := AxonContext.cur
    args := [null, null]
    return |Obj? v, Int i->Obj?|
    {
      fn.call(cx, args.set(0, v).set(1, Number.makeInt(i)))
    }
  }

  private static Func toGridPredicate(Str func, Callable fn)
  {
    cx := AxonContext.cur
    args := [null, null]
    return |Obj? row, Int i->Bool|
    {
      toBool(func, fn.call(cx, args.set(0, row).set(1, Number.makeInt(i))))
    }
  }

  private static Func toDictPredicate(Str func, Callable fn)
  {
    cx := AxonContext.cur
    args := [null, null]
    return |Obj? v, Obj? k->Bool|
    {
      toBool(func, fn.call(cx, args.set(0, v).set(1, k)))
    }
  }

  private static Func toListPredicate(Str func, Callable fn)
  {
    cx := AxonContext.cur
    args := [null, null]
    return |Obj? v, Int i->Bool|
    {
      toBool(func, fn.call(cx, args.set(0, v).set(1, Number.makeInt(i))))
    }
  }

  private static Func toStrPredicate(Str func, Callable fn)
  {
    cx := AxonContext.cur
    args := [null, null]
    return |Int ch, Int i->Bool|
    {
      toBool(func, fn.call(cx, args.set(0, Number.makeInt(ch)).set(1, Number.makeInt(i))))
    }
  }

  ** Callback result that must be Bool
  @NoDoc static Bool toBool(Str func, Obj? r) { r as Bool ?: throw fnReturnErr(func, "Bool", r) }

  private static Func toStrIterator(Callable fn)
  {
    cx := AxonContext.cur
    args := [null, null]
    return |Int ch, Int i->Obj?|
    {
      fn.call(cx, args.set(0, Number.makeInt(ch)).set(1, Number.makeInt(i)))
    }
  }

  private static Func toRangeIterator(Callable fn)
  {
    cx := AxonContext.cur
    args := [null]
    return |Int i->Obj?|
    {
      fn.call(cx, args.set(0, Number.makeInt(i)))
    }
  }

//////////////////////////////////////////////////////////////////////////
// Fold
//////////////////////////////////////////////////////////////////////////

  ** Fold a list or stream into a single value using given folding function.
  ** The folding function signature must be `(val, acc)` where val is the items
  ** being folded, and acc is an accumulator used to maintain
  ** state between iterations.  Lifecycle of a fold:
  **   1. Call `fn(foldStart, null)`, return initial accumulator state
  **   2. Call `fn(item, acc)` for every item, return new accumulator state
  **   3. Call `fn(foldEnd, acc)` return final result
  **
  ** See [hx.doc.haxall::Streams#fold] for streaming details.
  **
  ** The fold will short-circuit and halt immediately if the folding
  ** function returns [na()] for the accumulator state. The result of
  ** the fold is [na()] in this case.  A folding function should document
  ** its behavior when a collection contains [na()].
  **
  ** Built-in folding functions include:
  **   - [count()]
  **   - [sum()]
  **   - [avg()]
  **   - [min()]
  **   - [max()]
  **   - [hx.math::mean()]
  **   - [hx.math::median()]
  **   - [hx.math::rootMeanSquareErr()]
  **   - [hx.math::meanBiasErr()]
  **   - [hx.math::standardDeviation()]
  **
  ** Examples:
  **
  **     [1, 2, 3, 4].fold(max)  // fold list into its max value
  **     [1, 2, 3, 4].fold(avg)  // fold list into its average value
  **     [1, 2, na(), 3].fold(sum) // => na()
  **
  ** Example of writing your own custom fold function that
  ** used start/end values and has support for na():
  **
  **      average: (val, acc) => do
  **        if (val == foldStart()) return {sum:0, count:0}
  **        if (val == foldEnd()) return acc->sum / acc->count
  **        if (val == na()) return na()
  **        return {sum: acc->sum + val, count: acc->count + 1}
  **      end
  **
  ** Also see [reduce()] which is easier to use if doing your
  ** own simple rollup computation.
  @Api @Axon static Obj? fold(Obj? val, Callable fn)
  {
    if (val is MStream) return FoldStream(val, fn).run

    list := val as List ?: throw argTypeErr("fold", "val", "Stream or List", val)
    cx := AxonContext.cur
    args := Obj?[foldStartVal, null]
    r := fn.call(cx, args)
    na := list.eachWhile |item|
    {
      r = fn.call(cx, args.set(0, item).set(1, r))
      if (r === NA.val) return r
      return null
    }
    if (na != null) return na
    return fn.call(cx, args.set(0, foldEndVal).set(1, r))
  }

  ** Fold the values of the given column into a single value.
  ** The folding function uses the same semantics as [fold()].
  **
  ** Example:
  **
  **     readAll(site).foldCol("area", sum)
  @Api @Axon static Obj? foldCol(Grid grid, Str colName, Callable fn)
  {
    col := grid.col(colName)
    cx := AxonContext.cur
    args := Obj?[foldStartVal, null]
    r := fn.call(cx, args)
    na := grid.eachWhile |row|
    {
      r = fn.call(cx, args.set(0, row.val(col)).set(1, r))
      if (r === NA.val) return r
      return null
    }
    if (na != null) return na
    return fn.call(cx, args.set(0, foldEndVal).set(1, r))
  }

  ** Fold a set of columns in each row into a new folded column
  ** and return a new grid.  The columns to fold are selected by the
  ** `colSelector` function and removed from the result.  The selector
  ** may be a list of string names or a function which takes a Col
  ** and returns true to select it.  The folding function uses same
  ** semantics as [fold()].
  **
  **
  ** Example:
  **
  **     // consider grid 'g' with the following structure:
  **     a    b    c
  **     ---  ---  ---
  **     1    10   100
  **     2    20   200
  **
  **     // foldCols, add b and c together to create new bc column
  **     g.foldCols(["b", "c"], "bc", sum)
  **
  **     // yields this grid:
  **     a    bc
  **     ---  ---
  **     1    110
  **     2    220
  **
  **     // we could also replace list of col names with a function
  **     colSel: col => col.name == "b" or col.name == "c"
  **     g.foldCols(colSel, "bc", sum)
  @Api @Axon static Grid foldCols(Grid grid, Obj colSelector, Str newColName, Callable fn)
  {
    cx := AxonContext.cur

    // figure out which columns we are using for selection
    Col[]? cols := null
    if (colSelector is List)
    {
      cs := (Str[])colSelector
      cols = grid.cols.findAll |c| { cs.contains(c.name) }
    }
    else
    {
      cs := colSelector as Callable ?: throw argTypeErr("foldCols", "colSelector", "List or Func", colSelector)
      csArgs := [null]
      cols = grid.cols.findAll |c| { toBool("foldCols", cs.call(cx, csArgs.set(0, c))) }
    }

    // add new column
    origRows := grid.toRows
    removed  := grid.removeCols(cols.map |c->Str| { c.name })
    added    := removed.addCol(newColName, Etc.dict0) |ignore, i|
    {
      // fold row cols into new col
      row := origRows[i]
      args := Obj?[foldStartVal, null]
      r := fn.call(cx, args)
      cols.each |col| { r = fn.call(cx, args.set(0, row.val(col)).set(1, r)) }
      return fn.call(cx, args.set(0, foldEndVal).set(1, r))
    }
    return added
  }

  ** The fold start marker value
  @Api @Axon static Obj? foldStart() { foldStartVal }

  ** The fold end marker value
  @Api @Axon static Obj? foldEnd() { foldEndVal }

  private static const Str foldStartVal := "__foldStart__"
  private static const Str foldEndVal   := "__foldEnd__"

  ** Fold multiple values into their total count
  ** Return zero if no values.
  ** Fold accumulator or err if a fold func is called directly
  @NoDoc static Fold toFold(Str func, Obj? acc) { acc as Fold ?: throw ArgErr("$func is a fold func; use list.fold($func)") }

  private static Number toNum(Str func, Str param, Obj? val) { val as Number ?: throw argTypeErr(func, param, "Number", val) }

  @Api @Axon { meta = ["foldOn":"Obj"] }
  static Obj? count(Obj val, Obj? acc)
  {
    if (val === foldStartVal) return Fold.createAxon("count")
    fold := toFold("count", acc)
    if (val === foldEndVal) return fold.finish
    fold.add(val)
    return fold
  }

  ** Fold multiple values into their numeric sum.
  ** Return null if no values.
  @Api @Axon { meta = ["foldOn":"Number"] }
  static Obj? sum(Obj? val, Obj? acc)
  {
    if (val === foldStartVal) return Fold.createAxon("sum")
    fold := toFold("sum", acc)
    if (val === foldEndVal) return fold.finish
    if (val != null) fold.add(val)
    return fold
  }

  ** Compare two numbers and return the smaller one.  This function
  ** may also be used with [fold()] to return the smallest number (or
  ** null if no values).  Note number units are **not** checked nor
  ** considered for this comparison.
  **
  ** Examples:
  **
  **     min(7, 4)            >>  4
  **     [7, 2, 4].fold(min)  >>  2
  @Api @Axon { meta = ["foldOn":"Number"] }
  static Obj? min(Obj? val, Obj? acc)
  {
    if (val === foldStartVal) return Fold.createAxon("min")
    if (val === foldEndVal) return toFold("min", acc).finish
    if (acc is Fold)
    {
      // fold
      if (val != null) ((Fold)acc).add(val)
      return acc
    }
    else
    {
      // min(val, acc)
      if (val == null) return acc
      if (acc == null) return val
      return toNum("min", "val", val).min(toNum("min", "acc", acc))
    }
  }

  ** Compare two numbers and return the larger one.  This function
  ** may also be used with [fold()] to return the largest number (or
  ** null if no values).  Note number units are **not** checked nor
  ** considered for the comparison.
  **
  ** Examples:
  **
  **     max(7, 4)            >>  7
  **     [7, 2, 4].fold(max)  >>  7
  @Api @Axon { meta = ["foldOn":"Number"] }
  static Obj? max(Obj? val, Obj? acc)
  {
    if (val === foldStartVal) return Fold.createAxon("max")
    if (val === foldEndVal) return toFold("max", acc).finish
    if (acc is Fold)
    {
      // fold
      if (val != null) ((Fold)acc).add(val)
      return acc
    }
    else
    {
      // max(val, acc)
      if (val == null) return acc
      if (acc == null) return val
      return toNum("max", "val", val).max(toNum("max", "acc", acc))
    }
  }

  ** Fold multiple values into their standard average or arithmetic
  ** mean.  This function is the same as [math::mean](hx.math::mean()).  Null
  ** values are ignored.  Return null if no values.
  **
  ** Example:
  **
  **     [7, 2, 3].fold(avg)  >>  4
  @Api @Axon { meta = ["foldOn":"Number"] }
  static Obj? avg(Obj? val, Obj? acc)
  {
    if (val === foldStartVal) return Fold.createAxon("avg")
    fold := toFold("avg", acc)
    if (val === foldEndVal) return fold.finish
    if (val != null) fold.add(val)
    return fold
  }

  ** Fold multiple values to compute the difference between
  ** the max and min value. Return null if no values.
  **
  ** Example:
  **
  **     [7, 2, 3].fold(spread)  >>  5
  @Api @Axon { meta = ["foldOn":"Number"] }
  static Obj? spread(Obj? val, Obj? acc)
  {
    if (val === foldStartVal) return Fold.createAxon("spread")
    fold := toFold("spread", acc)
    if (val === foldEndVal) return fold.finish
    if (val != null) fold.add(val)
    return fold
  }

//////////////////////////////////////////////////////////////////////////
// Dict
//////////////////////////////////////////////////////////////////////////

  ** Get the marker value singleton [fan.xeto::Marker.val]
  @Api @Axon static Marker marker() { Marker.val }

  ** Get the none value singleton [fan.xeto::None.val]
  @Api @Axon static None none() { None.val }

  ** This method is for backward compatibility only - use [none()].
  @Api @Axon static None removeMarker() { None.val }

  ** Get NA not-available singleton [fan.haystack::NA.val]
  @Api @Axon static NA na() { NA.val }

  ** Return if the given string is legal tag name -
  ** see [fan.haystack::Etc.isTagName]
  @Api @Axon static Bool isTagName(Str n) { Etc.isTagName(n) }

  ** Given arbitrary string, convert to a safe tag name -
  ** see [fan.haystack::Etc.toTagName]
  @Api @Axon static Str toTagName(Str n) { Etc.toTagName(n) }

  ** Return new dict with every name converted to a safe tag name
  ** using [toTagName()].  If two names map to the same tag name,
  ** then the last one wins.
  **
  ** Example:
  **   {"content-type": "text/plain"}.toTagNames  >>  {content_type: "text/plain"}
  @Api @Axon static Dict toTagNames(Dict dict)
  {
    if (dict.eachWhile |v, n| { Etc.isTagName(n) ? null : n } == null) return dict
    acc := Str:Obj[:]
    dict.each |v, n| { acc[Etc.toTagName(n)] = v }
    return Etc.makeDict(acc)
  }

  ** Get the list of names used by a given dict
  @Api @Axon static Obj? names(Dict dict) { Etc.dictNames(dict) }

  ** Get the list of values used by a given dict
  @Api @Axon static Obj? vals(Dict dict) { Etc.dictVals(dict) }

  ** Function for the `->` operator.  If the given value is a dict/comp,
  ** then get a value by name, or throw UnknownNameErr if name not mapped.
  ** If the value is a Ref, then perform a checked `readById`, then perform
  ** the name lookup.  If the context binds Axon to Fantom, then any
  ** other object is asked with its own `trap` method.
  **
  ** The trap function maybe be accessed using the `->` shortcut operator:
  **
  **      dict->foo  >>>  dict.trap("foo")
  **
  ** See [hx.doc.haxall::AxonLang#get-and-trap-operators].
  @Api @Axon static Obj? _trap(Obj? val, Str name)
  {
    if (val is Dict)  return ((Dict)val).get(name) ?: throw trapErr(name)
    if (val is Comp)  return ((Comp)val).trap(name, null)
    cx := AxonContext.cur
    if (val is Ref) return (cx.deref(val) ?: throw UnknownRecErr(val.toStr)).get(name) ?: throw trapErr(name)
    if (val != null && cx.ffi != null) return cx.ffi.callTrap(cx, val, name)
    throw argTypeErr("trap", "val", "Dict, Comp, or Ref", val)
  }

  ** Err for trap on dict missing the tag
  private static UnknownNameErr trapErr(Str name)
  {
    if (name == "dis") return UnknownNameErr("Missing tag 'dis'; use x.dis() for display name")
    return UnknownNameErr("Missing tag '$name'")
  }
//////////////////////////////////////////////////////////////////////////
// Grid
//////////////////////////////////////////////////////////////////////////

  ** Get the meta-data from a grid or col as a dict.
  **
  ** Examples:
  **
  **     read(temp).hisRead(today).meta             // grid meta
  **     read(temp).hisRead(today).col("ts").meta   // column meta
  @Api @Axon static Dict meta(Obj? val)
  {
    if (val is Grid) return ((Grid)val).meta
    if (val is Col)  return ((Col)val).meta
    throw argTypeErr("meta", "val", "Grid or Col", val)
  }

  ** Get the columns from a grid as a list.
  **
  ** Example:
  **
  **     // get name of first column
  **     readAll(site).cols.first.name
  @Api @Axon static Col[] cols(Grid grid) { grid.cols }

  ** Get a column by its name.  If not resolved then
  ** return null or throw UnknownNameErr based on checked flag.
  **
  ** Example:
  **
  **     // get meta data for given columm
  **     read(temp).hisRead(today).col("ts").meta
  @Api @Axon static Col? col(Grid grid, Str name, Bool checked := true) { grid.col(name, checked) }

  ** Get the column names a list of strings.
  **
  ** Example:
  **
  **     readAll(site).colNames
  @Api @Axon static Str[] colNames(Grid grid) { grid.colNames}

  ** If val is a Col, get the column name.
  **
  ** Example:
  **
  **     // get name of first column
  **     readAll(site).cols.first.name
  @Api @Axon static Str name(Obj? val)
  {
    if (val is Col)  return ((Col)val).name
    throw argTypeErr("name", "val", "Col", val)
  }

  ** Return new grid with grid level meta-data replaced by given
  ** meta Dict.  Also see [addMeta()] and [hx.doc.haxall::Streams#setmeta].
  **
  ** Example:
  **
  **     read(temp).hisRead(today).setMeta({view:"table"})
  @Api @Axon static Obj setMeta(Obj grid, Dict meta)
  {
    if (grid is Grid) return ((Grid)grid).setMeta(meta)
    if (grid is MStream) return SetMetaStream(grid, meta)
    throw argTypeErr("setMeta", "grid", "Grid or Stream", grid)
  }

  ** Return new grid with additional grid level meta-data tags.
  ** Tags are added using [merge()] conventions.  Also see [setMeta()]
  ** and [hx.doc.haxall::Streams#addmeta].
  **
  ** Example:
  **
  **     read(temp).hisRead(today).addMeta({view:"table"})
  @Api @Axon static Obj addMeta(Obj grid, Dict meta)
  {
    if (grid is Grid) return ((Grid)grid).addMeta(meta)
    if (grid is MStream) return AddMetaStream(grid, meta)
    throw argTypeErr("addMeta", "grid", "Grid or Stream", grid)
  }

  ** Join two grids by column name.  Current implementation requires:
  **  - grids cannot have conflicting col names (other than join col)
  **  - each row in both grids must have a unique value for join col
  **  - grid level meta is merged
  **  - join column meta is merged
  @Api @Axon static Grid join(Grid a, Grid b, Str joinColName)
  {
    a.join(b, joinColName)
  }

  ** Join a list of grids into a single grid.  See [join()].
  @Api @Axon static Grid joinAll(Grid[] grids, Str joinColName)
  {
    if (grids.isEmpty) throw ArgErr("Grid.joinAll no grids specified")
    if (grids.size == 1) return grids.first
    result := grids.first
    grids.eachRange(1..-1) |x| { result = result.join(x, joinColName) }
    return result
  }

  ** Add a column to a grid by mapping each row to a new cell value.
  ** The `col` parameter may be a simple String name or may be a
  ** dictionary which must have a "name" tag (any other
  ** tags become column meta-data).  The mapping function takes
  ** `(row)` and returns the new cell values for the column.
  **
  ** Examples:
  **
  **     // add new column named areaMeter
  **     readAll(site).addCol("areaMeters") s => s->area.to(1m²)
  **
  **     // add new column named areaMeter with dis meta
  **     readAll(site).addCol({name:"areaMeters", dis:"Area Meters"}) s => s->area.to(1m²)
  @Api @Axon static Grid addCol(Grid grid, Obj? col, Callable fn)
  {
    Str? name := col as Str
    Dict meta := Etc.dict0
    if (col is Dict)
    {
      meta = col
      name = meta->name
    }
    if (name == null) throw argTypeErr("addCol", "col", "Str or Dict", col)
    return grid.addCol(name, meta, toGridIterator(fn))
  }

  ** Add grid b as a new set of columns to grid a.  If b contains
  ** duplicate column names, then they are given auto-generated
  ** unique names.  If b contains fewer rows then a, then the missing
  ** cells are filled with null.
  **
  ** Examples:
  **
  **     [{a:0, b:2}, {a:1, b:3}].toGrid.addCols({c:4}.toGrid)
  **     readAll(rtu).addCols(readAll(meter))
  @Api @Axon static Grid addCols(Grid a, Grid b)
  {
    a.addCols(b)
  }

  ** Return a new grid with the given column renamed.
  **
  ** Example:
  **
  **     readAll(site).renameCol("dis", "title")
  @Api @Axon static Grid renameCol(Grid grid, Str oldName, Str newName)
  {
    grid.renameCol(oldName, newName)
  }

  ** Return a new grid with multiple columns renamed.
  ** Mapping must be a dict of old to new names.  Old column names
  ** not found are ignored.
  **
  ** Example:
  **
  **     readAll(site).renameCols({dis:"title", geoAddr:"subtitle"})
  @Api @Axon static Grid renameCols(Grid grid, Dict mapping)
  {
    Etc.dictEach(mapping) |v| { if (v isnot Str) throw argTypeErr("renameCols", "mapping", "Dict of Str", v) }
    return grid.renameCols((Str:Str)Etc.dictToMap(mapping))
  }

  ** Return a new grid with the columns reordered.  The given list
  ** of names represents the new order and must contain the same current
  ** column names.  Any columns not specified are removed.  Also
  ** see [colNames()], [moveTo()], and [hx.doc.haxall::Streams#reordercols].
  **
  ** Example:
  **
  **     // move name to first col, and foo to last col
  **     cols: grid.colNames.moveTo("name", 0).moveTo("foo", -1)
  **     return grid.reorderCols(cols)
  @Api @Axon static Obj reorderCols(Obj grid, Str[] colNames)
  {
    if (grid is Grid) return ((Grid)grid).reorderCols(colNames)
    if (grid is MStream) return ReorderColsStream(grid, colNames)
    throw argTypeErr("reorderCols", "grid", "Grid or Stream", grid)
  }

  ** Return a new grid with column meta-data replaced by given meta dict.
  ** If column not found, then return given grid.
  ** Also see [addColMeta()] and [hx.doc.haxall::Streams#setcolmeta].
  @Api @Axon static Obj setColMeta(Obj grid, Str name, Dict meta)
  {
    if (grid is Grid) return ((Grid)grid).setColMeta(name, meta)
    if (grid is MStream) return SetColMetaStream(grid, name, meta)
    throw argTypeErr("setColMeta", "grid", "Grid or Stream", grid)
  }

  ** Return a new grid with additional column meta-data.
  ** If column not found, then return given grid.
  ** Column meta is added using [merge()] conventions.  Also
  ** see [setColMeta()] and [hx.doc.haxall::Streams#addcolmeta].
  @Api @Axon static Obj addColMeta(Obj grid, Str name, Dict meta)
  {
    if (grid is Grid) return ((Grid)grid).addColMeta(name, meta)
    if (grid is MStream) return AddColMetaStream(grid, name, meta)
    throw argTypeErr("addColMeta", "grid", "Grid or Stream", grid)
  }

  ** Return a new grid with the given column removed.
  ** If the column doesn't exist, then return given grid.
  ** Also see [hx.doc.haxall::Streams#removecol].
  @Api @Axon static Obj removeCol(Obj grid, Obj col)
  {
    if (grid is Grid) return ((Grid)grid).removeCol(col)
    if (grid is MStream) return RemoveColsStream(grid, [col])
    throw argTypeErr("removeCol", "grid", "Grid or Stream", grid)
  }

  ** Return a new grid with all the given columns removed.
  ** Columns can be Str names or Col instances.
  ** Also see [hx.doc.haxall::Streams#removecols].
  @Api @Axon static Obj removeCols(Obj grid, Obj[] cols)
  {
    if (grid is Grid) return ((Grid)grid).removeCols(cols)
    if (grid is MStream) return RemoveColsStream(grid, cols)
    throw argTypeErr("removeCols", "grid", "Grid or Stream", grid)
  }

  ** Return a new grid with keeps the given columns, but removes
  ** all the others.  Columns can be Str names or Col instances.
  ** Also see [hx.doc.haxall::Streams#keepcols].
  **
  ** Example:
  **
  **     readAll(site).keepCols(["id", "area"])
  @Api @Axon static Obj keepCols(Obj grid, Obj[] cols)
  {
    if (grid is Grid) return ((Grid)grid).keepCols(cols)
    if (grid is MStream) return KeepColsStream(grid, cols)
    throw argTypeErr("keepCols", "grid", "Grid or Stream", grid)
  }

  ** Add an additional Dict row to the end of a grid.
  **
  ** Example:
  **
  **     readAll(site).addRow({dis:"New Row"})
  @Api @Axon static Grid addRow(Grid grid, Dict newRow) { addRows(grid, [newRow]) }

  ** Add an list of rows to the end of a grid.
  ** The newRows may be expressed as list of Dict or a Grid.
  **
  ** Example:
  **
  **     readAll(site).addRows(readAll(equip))
  @Api @Axon static Grid addRows(Grid grid, Obj newRows)
  {
    // if no new rows return original grid
    newRowsSize := 0
    if (newRows is List) newRowsSize = ((List)newRows).size
    else if (newRows is Grid) newRowsSize = ((Grid)newRows).size
    else throw argTypeErr("addRows", "newRows", "List or Grid", newRows)
    if (newRowsSize == 0) return grid

    // build up list of new rows
    rows := Dict[,]
    rows.capacity = grid.size + newRowsSize
    grid.each |row| { rows.add(row) }
    if (newRows is List) ((List)newRows).each |x| { rows.add(x as Dict ?: throw argTypeErr("addRows", "newRows", "List of Dict", x)) }
    else ((Grid)newRows).each |row| { rows.add(row) }

    // find all unique column names with existing meta
    cols := Str:Dict[:]
    cols.ordered = true
    grid.cols.each |col| { cols[col.name] = col.meta }
    rows.each |r|
    {
      Etc.dictEach(r) |v, n| { if (cols[n] == null) cols[n] = Etc.dict0 }
    }

    // if we have a column called empty with all nulls, then strip it;
    // this is the degenerate case of starting off with an empty grid
    if (cols.size > 1 && cols["empty"] != null && rows.all { it.missing("empty") })
      cols.remove("empty")

    gb := GridBuilder()
    gb.setMeta(grid.meta)
    cols.each |meta, name|  { gb.addCol(name, meta) }
    gb.addDictRows(rows)
    return gb.toGrid
  }

  ** Get a grid row as a list of cells.  Sparse cells are included as null.
  ** Also see [colToList()].
  **
  ** Example:
  **
  **     readAll(equip).first.rowToList
  @Api @Axon static Obj?[] rowToList(Row row)
  {
    row.cells ?: row.grid.cols.map |c->Obj?| { row.val(c) }
  }

  ** Get a column as a list of the cell values ordered by row.
  ** Also see [rowToList()].
  **
  ** Example:
  **
  **     readAll(site).colToList("dis")
  @Api @Axon static Obj?[] colToList(Grid grid, Obj col) { grid.colToList(col) }

  ** Perform a matrix transpose on the grid.  The cells of the
  ** first column because the display names for the new columns.
  ** Columns 1..n become the new rows.
  **
  ** Example:
  **
  **     readAll(site).transpose
  @Api @Axon static Grid transpose(Grid grid) { grid.transpose }

  ** Given a grid of records, assign new ids and swizzle all internal
  ** ref tags.  Each row of the grid must have an `id` tag.  A new id
  ** is generated for each row, and any Ref tags which used one of
  ** the old ids is replaced with the new id.  This function is handy
  ** for copying graphs of recs such as site/equip/point trees.
  @Api @Axon static Grid swizzleRefs(Grid grid)
  {
    oldToNewIds := Ref:Ref[:]
    grid.each |r| { oldToNewIds[r.id] = Ref.gen }
    return swizzleRefsVal(oldToNewIds, grid)
  }

  ** Swizzle utility
  @NoDoc static Obj? swizzleRefsVal(Ref:Ref oldToNewIds, Obj? v)
  {
    Etc.mapRefs(v) |x| { oldToNewIds.get(x, x) }
  }

  ** Replace every grid cell with the given `from` value with the `to` value.
  ** The resulting grid has the same grid and col meta.  Replacement comparison
  ** is by via equality via `==` operator, so it will only replace
  ** scalar values or null.
  **
  ** Example:
  **
  **     grid.gridReplace(null, 0)   // replace all null cells with zero
  **     grid.gridReplace(na(), 0)   // replace all NA cells with zero
  @Api @Axon static Grid gridReplace(Grid grid, Obj? from, Obj? to) { grid.replace(from, to) }

//////////////////////////////////////////////////////////////////////////
// Numeric Stuff
//////////////////////////////////////////////////////////////////////////

  ** Call the specified function the given number
  ** of times passing the counter.
  @Api @Axon static Obj? times(Number times, Callable fn)
  {
    cx := AxonContext.cur
    args := Obj?[null]
    times.toInt.times |i| { fn.call(cx, args.set(0, Number(i))) }
    return null
  }

  ** Return if an integer is an odd number.
  @Api @Axon static Obj? isOdd(Number val) { val.toInt.isOdd }

  ** Return if an integer is an even number.
  @Api @Axon static Obj? isEven(Number val) { val.toInt.isEven }

  ** Return absolute value of a number, if null return null
  @Api @Axon static Obj? abs(Number? val) { val?.abs }

  ** Return if `val` is the Number representation of not-a-number
  @Api @Axon static Bool isNaN(Obj? val) { val is Number && ((Number)val).isNaN }

  ** Return the Number representation of not-a-number
  @Api @Axon static Number nan() { Number.nan }

  ** Return the Number representation positive infinity
  @Api @Axon static Number posInf() { Number.posInf }

  ** Return the Number representation negative infinity
  @Api @Axon static Number negInf() { Number.negInf }

  ** Clamp the number val between the min and max.  If its less than min
  ** then return min, if its greater than max return max, otherwise return
  ** val itself.  The min and max must have matching units or be unitless.
  ** The result is always in the same unit as val.
  **
  ** Examples:
  **
  **     14.clamp(10, 20)     >>   14    // is between 10 and 20
  **     3.clamp(10, 20)      >>   10    // clamps to min 10
  **     73.clamp(10, 20)     >>   20    // clamps to max 20
  **     45°F.clamp(60, 80)   >>   60°F  // min/max can be unitless
  @Api @Axon static Number clamp(Number val, Number min, Number max) { val.clamp(min, max) }

//////////////////////////////////////////////////////////////////////////
// General Time Stuff
//////////////////////////////////////////////////////////////////////////

  ** Return today's Date according to context's time zone
  @Api @Axon static Date today() { Date.today }

  ** Return yesterday's Date according to context's time zone
  @Api @Axon static Date yesterday() { Date.today - 1day}

  ** Return current DateTime according to context's time zone.
  ** This function will use a cached version which is only
  ** accurate to within 250ms (see [fan.sys::DateTime.now] for details).
  ** Also see [nowTicks()] and [nowUtc()].
  @Api @Axon static DateTime now() { DateTime.now }

  ** Return current DateTime in UTC.  This function will use a  cached
  ** version which is only accurate to within 250ms (see [fan.sys::DateTime.nowUtc]
  ** for details).  Also see [now()] and [nowTicks()].
  @Api @Axon static DateTime nowUtc() { DateTime.nowUtc }

  ** Return current time as nanosecond ticks since 1 Jan 2000 UTC.
  ** Note that the 64-bit floating point representations of nanosecond
  ** ticks will lose accuracy below the microsecond.  Also see [now()].
  @Api @Axon static Number nowTicks() { Number(DateTime.nowTicks, Number.ns) }

  ** Return if a timestamp is contained within a Date range.
  ** Range may be any value supported by [toDateSpan()].  Timestamp
  ** may be either a Date or a DateTime.  Also see [contains()].
  **
  ** Examples:
  **
  **     ts.occurred(thisWeek)
  **     ts.occurred(pastMonth())
  **     ts.occurred(2010-01-01..2010-01-15)
  @Api @Axon static Obj? occurred(Obj? ts, Obj? range)
  {
    // ts as date
    if (ts is DateTime) ts = ((DateTime)ts).date
    else if (ts isnot Date) throw argTypeErr("occurred", "ts", "Date or DateTime", ts)
    date := (Date)ts

    return toDateSpan(range).contains(date)
  }

//////////////////////////////////////////////////////////////////////////
// Range
//////////////////////////////////////////////////////////////////////////

  ** Start value of a DateSpan, Span or a range.
  @Api @Axon static Obj? start(Obj? val)
  {
    if (val is Span) return ((Span)val).start
    if (val is DateSpan) return ((DateSpan)val).start
    if (val is ObjRange) return ((ObjRange)val).start
    throw argTypeErr("start", "val", "Span, DateSpan, or Range", val)
  }

  ** End value of a DateSpan, Span, or a range.
  @Api @Axon static Obj? end(Obj? val)
  {
    if (val is Span) return ((Span)val).end
    if (val is DateSpan) return ((DateSpan)val).end
    if (val is ObjRange) return ((ObjRange)val).end
    throw argTypeErr("end", "val", "Span, DateSpan, or Range", val)
  }

  ** DateSpan for this week as `sun..sat` (uses locale start of week)
  @Api @Axon static DateSpan thisWeek() { DateSpan.thisWeek }

  ** DateSpan for this month as `1st..28-31`
  @Api @Axon static DateSpan thisMonth() { DateSpan.thisMonth }

  ** DateSpan for this 3 month quarter
  @Api @Axon static DateSpan thisQuarter() { DateSpan.thisQuarter }

  ** DateSpan for this year `Jan-1..Dec-31`
  @Api @Axon static DateSpan thisYear() { DateSpan.thisYear }

  ** DateSpan for last 7 days as `today-7days..today`
  @Api @Axon static DateSpan pastWeek() { DateSpan.pastWeek }

  ** DateSpan for last 30days `today-30days..today`
  @Api @Axon static DateSpan pastMonth() { DateSpan.pastMonth }

  ** DateSpan for this past `today-365days..today`
  @Api @Axon static DateSpan pastYear() { DateSpan.pastYear }

  ** DateSpan for week previous to this week `sun..sat` (uses locale start of week)
  @Api @Axon static DateSpan lastWeek() { DateSpan.lastWeek }

  ** DateSpan for month previous to this month `1..28-31`
  @Api @Axon static DateSpan lastMonth() { DateSpan.lastMonth }

  ** DateSpan for 3 month quarter previous to this quarter
  @Api @Axon static DateSpan lastQuarter() { DateSpan.lastQuarter }

  ** DateSpan for year previous to this year `Jan-1..Dec-31`
  @Api @Axon static DateSpan lastYear() { DateSpan.lastYear}

  ** Get the first day of given date's month.
  ** Also see [lastOfMonth()].
  **
  ** Example:
  **
  **     2009-10-28.firstOfMonth  >>  2009-10-01
  @Api @Axon static Date firstOfMonth(Date date) { date.firstOfMonth }

  ** Get the last day of the date's month.
  ** Also see [firstOfMonth()].
  **
  ** Example:
  **
  **     2009-10-28.lastOfMonth  >>  2009-10-31
  @Api @Axon static Date lastOfMonth(Date date) { date.lastOfMonth }

  ** Convert the following objects into a [fan.haystack::DateSpan]:
  **   - `Func`: function which evaluates to date range
  **   - `DateSpan`: return itself
  **   - `Date`: one day range
  **   - `Span`: return [fan.haystack::Span.toDateSpan]
  **   - `Str`: evaluates to [fan.haystack::DateSpan.fromStr]
  **   - `Date..Date`: starting and ending date (inclusive)
  **   - `Date..Number`: starting date and num of days (day unit required)
  **   - `DateTime..DateTime`: use starting/ending dates; if end is midnight,
  **     then use previous date
  **   - `Number`: convert as year
  **   - null: use projMeta dateSpanDefault or default to today (deprecated)
  **
  ** Examples:
  **
  **     toDateSpan(2010-07-01..2010-07-03)  >>  01-Jul-2010..03-Jul-2010
  **     toDateSpan(2010-07-01..60day)       >>  01-Jul-2010..29-Aug-2010
  **     toDateSpan(2010-07)                 >>  01-Jul-2010..31-Jul-2010
  **     toDateSpan(2010)                    >>  01-Jan-2010..31-Dec-2010
  **     toDateSpan(pastWeek) // on 9 Aug    >>  02-Aug-2010..09-Aug-2010
  @Api @Axon static DateSpan toDateSpan(Obj? x)
  {
    if (x == null) return AxonContext.cur.toDateSpanDef
    return Etc.toDateSpan(x)
  }

  ** Convert the following objects into a [fan.haystack::Span]:
  **   - `Span`: return itself
  **   - `Span+tz`: update timezone using same dates only if aligned to midnight
  **   - `Str`: return [fan.haystack::Span.fromStr] using current timezone
  **   - `Str+tz`: return [fan.haystack::Span.fromStr] using given timezone
  **   - `DateTime..DateTime`: range of two DateTimes
  **   - `Date..DateTime`: start day for date until the end timestamp
  **   - `DateTime..Date`: start timestamp to end of day for end date
  **   - `DateTime`: span of a single timestamp
  **   - `DateSpan`: anything accepted by [toDateSpan()] in current timezone
  **   - `DateSpan+tz`: anything accepted by [toDateSpan()] using given timezone
  @Api @Axon static Span toSpan(Obj? x, Str? tz := null)
  {
    if (x == null) x = AxonContext.cur.toDateSpanDef
    return Etc.toSpan(x, tz != null ? TimeZone.fromStr(tz) : null)
  }

  ** Use [toSpan()]
  @NoDoc @Deprecated { msg = "Use toSpan" }
  @Api @Axon static Span toDateTimeSpan(Obj? a, Obj? b := null)
  {
    if (b != null && b isnot Str) throw argTypeErr("toDateTimeSpan", "b", "Str", b)
    return toSpan(a, b)
  }


  ** Number of whole days in a span
  @Api @Axon static Number numDays(Obj? span)
  {
    Number(toSpan(span).numDays, Number.day)
  }

  ** Iterate the days of a span.  The `dates` argument may be any object
  ** converted into a date range by [toDateSpan()].  The given function is
  ** called with a `Date` argument for each iterated day.
  **
  ** Example:
  **
  **     f: day => echo(day)
  **     eachDay(2010-07-01..2010-07-03, f) >> iterate Jul 1st, 2nd, 3rd
  **     eachDay(2010-07, f)                >> iterate each day of July 2010
  **     eachDay(pastWeek, f)               >> iterate last 7 days
  @Api @Axon static Obj? eachDay(Obj dates, Callable fn)
  {
    cx := AxonContext.cur
    args := Obj?[null]
    toDateSpan(dates).eachDay |date| { fn.call(cx, args.set(0, date)) }
    return null
  }

  ** Iterate the months of a span.  The `dates` argument may be any object
  ** converted into a date range by [toDateSpan()].  The given function is
  ** called with a `DateSpan` argument for each interated month.
  **
  ** Examples:
  **
  **     // iterate each month in 2010, and echo data range
  **     eachMonth(2010) d => echo(d)
  **
  **     // call f once for current method
  **     eachMonth(today(), f)
  @Api @Axon static Obj? eachMonth(Obj dates, Callable fn)
  {
    cx := AxonContext.cur
    args := Obj?[null]
    toDateSpan(dates).eachMonth |span| { fn.call(cx, args.set(0, span)) }
    return null
  }

//////////////////////////////////////////////////////////////////////////
// Date/Time
//////////////////////////////////////////////////////////////////////////

  ** Get year as integer such as 2010 from date or datetime
  ** Err for date accessor arg
  private static ArgErr dateErr(Str func, Obj val) { argTypeErr(func, "val", "Date or DateTime", val) }

  ** Err for time accessor arg
  private static ArgErr timeErr(Str func, Obj val) { argTypeErr(func, "val", "Time or DateTime", val) }

  @Api @Axon static Obj? year(Obj d)
  {
    if (d is Date) return Number.makeInt(((Date)d).year, unitYear)
    if (d is DateTime) return Number.makeInt(((DateTime)d).year, unitYear)
    throw dateErr("year", d)
  }

  ** Get month as integer between 1 to 12 from date or datetime
  @Api @Axon static Obj? month(Obj d)
  {
    if (d is Date) return Number.makeInt(((Date)d).month.ordinal + 1, unitMo)
    if (d is DateTime) return Number.makeInt(((DateTime)d).month.ordinal + 1, unitMo)
    throw dateErr("month", d)
  }

  ** Get day of month as integer between 1 to 31 from date or datetime.
  @Api @Axon static Obj? day(Obj d)
  {
    if (d is Date) return Number.makeInt(((Date)d).day, unitDay)
    if (d is DateTime) return Number.makeInt(((DateTime)d).day, unitDay)
    throw dateErr("day", d)
  }

  ** Get hour of day as integer between 0 to 23 from time or datetime
  @Api @Axon static Obj? hour(Obj t)
  {
    if (t is Time) return Number.makeInt(((Time)t).hour, unitHour)
    if (t is DateTime) return Number.makeInt(((DateTime)t).hour, unitHour)
    throw timeErr("hour", t)
  }

  ** Get minutes of the time as integer between 0 to 59 from time or datetime
  @Api @Axon static Obj? minute(Obj t)
  {
    if (t is Time) return Number.makeInt(((Time)t).min, unitMin)
    if (t is DateTime) return Number.makeInt(((DateTime)t).min, unitMin)
    throw timeErr("minute", t)
  }

  ** Get seconds of the time as integer between 0 to 59 from time or datetime
  @Api @Axon static Obj? second(Obj t)
  {
    if (t is Time) return Number.makeInt(((Time)t).sec, unitSec)
    if (t is DateTime) return Number.makeInt(((DateTime)t).sec, unitSec)
    throw timeErr("second", t)
  }

  ** Get weekday as integer from 0 to 6 of Date or DateTime.
  ** Zero indicates Sunday and 6 indicates Saturday
  @Api @Axon static Number weekday(Obj t)
  {
    if (t is Date) return Number.makeInt(((Date)t).weekday.ordinal, unitDay)
    if (t is DateTime) return Number.makeInt(((DateTime)t).weekday.ordinal, unitDay)
    throw dateErr("weekday", t)
  }

  ** Does the given Date or DateTime fall on Sat or Sun
  @Api @Axon static Obj? isWeekend(Obj t)
  {
    w := weekday(t)
    return w.toFloat == 0f || w.toFloat == 6f
  }

  ** Does the given Date or DateTime fall on Mon, Tue, Wed, Thu, or Fri
  @Api @Axon static Obj? isWeekday(Obj t)
  {
    w := weekday(t)
    return w.toFloat != 0f && w.toFloat != 6f
  }

  ** Get timezone as city name string in tzinfo database from datetime.
  ** If the datetime is null then return the environment default timezone.
  @Api @Axon static Obj? tz(DateTime? dt := null) { (dt?.tz ?: TimeZone.cur).name }

  ** Construct a DateTime from a date, time, and timezone name.
  ** If timezone is null, use system default.
  @Api @Axon static Obj? dateTime(Date d, Time t, Str? tz := null)
  {
    d.toDateTime(t, tz == null ? TimeZone.cur : TimeZone(tz))
  }

  ** If val is a DateTime: get date portion of the timestamp.
  ** If val is a Number: construct a date instance from year, month, day
  **
  ** Examples:
  **
  **     now().date         // same as today()
  **     date(2010, 12, 1)  // same as 2010-12-01
  @Api @Axon static Obj? date(Obj val, Number? month := null, Number? day := null)
  {
    if (val is DateTime) return ((DateTime)val).date
    if (val is Number) return Date(((Number)val).toInt, Month.vals[month.toInt-1], day.toInt)
    throw argTypeErr("date", "val", "DateTime or Number", val)
  }

  ** If val is a DateTime: get time portion of the timestamp.
  ** If val is a Number: construct a time instance from hour, minutes,
  ** secs (truncated to nearest second).
  **
  ** Examples:
  **
  **     now().time      // current time
  **     time(20, 45)    // same as 20:45
  @Api @Axon static Obj? time(Obj val, Number? minutes := null, Number secs := Number.zero)
  {
    if (val is DateTime) return ((DateTime)val).time
    if (val is Number) return Time(((Number)val).toInt, minutes.toInt, secs.toInt)
    throw argTypeErr("time", "val", "DateTime or Number", val)
  }

  ** Convert a DateTime or Span to another timezone:
  **
  **      now().toTimeZone("Chicago")
  **      now().toTimeZone("UTC")
  @Api @Axon static Obj? toTimeZone(Obj val, Str tz)
  {
    if (val is DateTime) return ((DateTime)val).toTimeZone(TimeZone.fromStr(tz))
    if (val is Span) return ((Span)val).toTimeZone(TimeZone.fromStr(tz))
    throw argTypeErr("toTimeZone", "val", "DateTime or Span", val)
  }

  ** Get the number of days in a given month.  The month parameter may be:
  **   - Date: returns number of days in given month (uses month/year, ignores day)
  **   - Number 1-12: returns days in month for current year
  **   - null: returns day in current month
  **
  ** Examples:
  **
  **     numDaysInMonth()            >>>  days in current month
  **     numDaysInMonth(1)           >>>  31day (days in January)
  **     numDaysInMonth(6)           >>>  30day (days in June)
  **     numDaysInMonth(2)           >>>  28day or 29day (days for Feb this year)
  **     numDaysInMonth(2012-02-13)  >>>  29day (days in Feb for leap year)
  @Api @Axon static Number numDaysInMonth(Obj? month := null)
  {
    Date? d
    if (month is Date) d = month
    else if (month is Number) d = Date(Date.today.year, Month.vals[((Number)month).toInt - 1], 1)
    else if (month == null) d = Date.today
    else throw argTypeErr("numDaysInMonth", "month", "Date or Number", month)
    return Number.makeInt(d.month.numDays(d.year), Number.day)
  }

  ** Return if a year is a leap year. Year must be four digit Number such as 2020.
  @Api @Axon static Bool isLeapYear(Number year) { DateTime.isLeapYear(year.toInt) }

  ** Return if a DateTime is in daylight saving time.  For the given DateTime
  ** and its specific timezone, return true if the time is in daylight savings
  ** time or false if standard time.
  @Api @Axon static Bool dst(DateTime dt) { dt.dst }

  ** Given a DateTime in a specific timezone, return the number of hours
  ** in the day.  Dates which transition to DST will be 23 hours and days
  ** which transition back to standard time will be 25 hours.
  @Api @Axon static Number hoursInDay(DateTime dt) { Number(dt.hoursInDay) }

  ** Given a DateTime or Date, return the day of the year.  The result
  ** is a number between 1 and 365 (or 1 to 366 if a leap year).
  @Api @Axon static Number dayOfYear(Obj val)
  {
    if (val is Date) return Number.makeInt(((Date)val).dayOfYear, unitDay)
    if (val is DateTime) return Number.makeInt(((DateTime)val).dayOfYear, unitDay)
    throw dateErr("dayOfYear", val)
  }

  ** Given a DateTime or Date, return the week number of the year.  The
  ** result is a number between 1 and 53 using the given start of week weekday
  ** as number 0-6 (defaults start of week for current locale).
  @Api @Axon static Number weekOfYear(Obj val, Number? startOfWeek := null)
  {
    sow := startOfWeek != null ? Weekday.vals[startOfWeek.toInt] : Weekday.localeStartOfWeek
    if (val is Date) return Number.makeInt(((Date)val).weekOfYear(sow), unitWeek)
    if (val is DateTime) return Number.makeInt(((DateTime)val).weekOfYear(sow), unitWeek)
    throw dateErr("weekOfYear", val)
  }

  ** Return current locale's start of weekday.  Weekday is
  ** returned as integer from 0 (Sunday) to 6 (Saturday).
  @Api @Axon static Number startOfWeek()
  {
    Number.makeInt((Weekday.localeStartOfWeek).ordinal, unitDay)
  }

  ** Given a DateTime return Number of milliseconds since Unix epoch.
  ** The epic is defined as 1-Jan-1970 UTC.  Also see [fromJavaMillis()].
  @Api @Axon static Number toJavaMillis(DateTime dt) { Number(dt.toJava, Number.ms) }

  ** Given Number of milliseconds since Unix epoch return a DateTime.
  ** The epic is defined as 1-Jan-1970 UTC.  If timezone is null, use system
  ** default.  Also see [toJavaMillis()].
  @Api @Axon static DateTime fromJavaMillis(Number millis, Str? tz := null)
  {
    DateTime.fromJava(millis.toInt, tz == null ? TimeZone.cur : TimeZone(tz), false)
  }

//////////////////////////////////////////////////////////////////////////
// Units
//////////////////////////////////////////////////////////////////////////

  ** Given an optional value return true if the SI metric system should be
  ** used.  Return false if the United States customary unit system should be
  ** used.  The following rules are used:
  **   - if val is a dict with [ph::PhEntity.geoCountry] return return false if "US"
  **   - if number or rec with [ph::PhEntity.unit] and unit is known to be a US
  **     customary unit return false (right now we only check
  **     for °F and Δ°F)
  **   - fallback to locale of hosting server, see [fan.sys::Locale]
  **
  ** Examples:
  **
  **      isMetric({geoCountry:"US"})  >>  false
  **      isMetric({geoCountry:"FR"})  >>  true
  **      isMetric(75°F)               >>  false
  **      isMetric({unit:"Δ°C"})       >>  true
  **      isMetric()                   >>  fallback to server locale
  @Api @Axon static Bool isMetric(Obj? val := null)
  {
    if (val is Number)
    {
      unit := ((Number)val).unit
      if (unit != null)
      {
        metric := isUnitMetric(unit)
        if (metric != null) return metric
      }
    }

    if (val is Dict)
    {
      rec := (Dict)val

      geoCountry := rec["geoCountry"]
      if (geoCountry != null) return  geoCountry != "US"

      unit := rec["unit"]
      if (unit != null)
      {
        metric := isUnitMetric(Unit.fromStr(unit))
        if (metric != null) return metric
      }
    }

    return Locale.cur.country != "US"
  }

  private static Bool? isUnitMetric(Unit unit)
  {
    if (unit === Number.F || unit === Number.Fdeg) return false
    if (unit === Number.C || unit === Number.Cdeg) return true
    return null
  }

  ** Given a number return its unit string or null.
  ** If the val is null, then return null.
  @Api @Axon static Str? unit(Number? val) { val?.unit?.toStr }

  ** Return if the two numbers have the same unit.  If either
  ** of the numbers if null return false.
  @Api @Axon static Bool unitsEq(Number? a, Number? b)
  {
    if (a == null || b == null) return false
    return a.unit == b.unit
  }

  ** Convert a number to the given unit.  If the units are not
  ** of the same dimension then an exception is raised.  The
  ** target unit can be a string or a Number.  If target unit
  ** is a Number, then the scalar value is ignored, but by
  ** convention should be 1.  Also see [as()] function to set a
  ** unit without conversion.
  **
  ** Examples:
  **
  **      10kWh.to(1BTU)
  **      10kWh.to("BTU")
  **      75°F.to(1°C)
  **      to(75°F, 1°C)
  @Api @Axon static Number? to(Number? val, Obj? unit)
  {
    if (val == null) return null
    if (unit == null) return Number(val.toFloat)
    u := toUnit("to", unit)
    if (val.unit === u) return val
    if (val.unit == null)  return Number(val.toFloat, u)
    if (u == null) return Number(val.toFloat)
    return Number(val.unit.convertTo(val.toFloat, u), u)
  }

  ** Set the unit of a number.  Unlike [to()] function, no conversion of
  ** the scalar of the number is performed.  The target unit can be a
  ** unit string or a number in which case the scalar value of the
  ** unit parameter is ignored (by convention should be 1).
  **
  ** Examples:
  **
  **     75°F.as(1°C)
  **     75°F.as("°C")
  @Api @Axon static Number? _as(Number? val, Obj? unit)
  {
    if (val == null) return null
    if (unit == null) return val
    u := toUnit("as", unit)
    if (val.unit === u) return val
    return Number(val.toFloat, u)
  }

  ** Unit from Str or Number for to() and as()
  private static Unit? toUnit(Str func, Obj unit)
  {
    if (unit is Number) return ((Number)unit).unit
    if (unit is Str) return Number.loadUnit(unit)
    throw argTypeErr(func, "unit", "Str or Number", unit)
  }

//////////////////////////////////////////////////////////////////////////
// Defs
//////////////////////////////////////////////////////////////////////////

  ** Return if the value is a member of the spec.  A value fits if its
  ** spec fits the given spec via [hx.xeto::specFits()].  A dict's spec
  ** is its 'spec' tag or 'sys::Dict' if untyped.  A dict also fits a
  ** sugar spec if its spec is-a the sugar's nominal anchor and it has
  ** every constraint tag.  Fits never checks required slots or queries;
  ** use [hx.xeto::validate()] for that.
  **
  ** The spec is used as given: pass the extended spec from [hx.xeto::specx()]
  ** to also apply constraints added to a sugar spec by mixins.
  **
  ** Examples:
  **
  **     fits("hi", Str)                                   >>  true
  **     fits("hi", Dict)                                  >>  false
  **     fits({}, Dict)                                    >>  true
  **     fits({equip}, Equip)                              >>  false
  **     fits(Str, Spec)                                   >>  true
  **     fits({spec:@ph::Ahu}, Equip)                      >>  true
  **     fits({spec:@ph.points::DuctFanRunCmd, discharge},
  **          DischargeFanRunCmd)                          >>  true
  **     fits(rec, specx(MySugar))                         >> include mixins
  @Api @Axon static Bool fits(Obj? val, Spec spec)
  {
    AxonContext.cur.ns.fits(val, spec)
  }

  ** Use [fits()]
  @NoDoc @Deprecated { msg = "Use fits" }
  @Api @Axon static Bool _is(Obj? val, Spec spec) { fits(val, spec) }

  ** Lookup a def by its symbol name (Str or Symbol).  If not found
  ** return null or raise UnknownDefErr based on checked flag.  The
  ** result is returned as the definition's normalized dict representation.
  ** Deprecated: defs will be removed in a future version.
  @Api @Axon static Def? def(Obj symbol, Bool checked := true)
  {
    symbol as Def ?: AxonContext.cur.defs.def(symbol.toStr, checked)
  }

  ** List all definitions in the context namespace as `Def[]`.
  ** Deprecated: defs will be removed in a future version.
  @Api @Axon static Def[] defs()
  {
    AxonContext.cur.defs.defs.sort
  }

  ** List tag definitions in the context namespace as `Def[]`.
  ** Deprecated: defs will be removed in a future version.
  @Api @Axon static Def[] tags()
  {
    defs := AxonContext.cur.defs.findDefs |d| { d.symbol.type.isTag }
    return defs.sort
  }

  ** List term definitions (tags and conjuncts) in the context namespace as `Def[]`.
  ** Deprecated: defs will be removed in a future version.
  @Api @Axon static Def[] terms()
  {
    defs := AxonContext.cur.defs.findDefs |d| { d.symbol.type.isTerm }
    return defs.sort
  }

  ** List conjunct definitions in the context namespace as `Def[]`.
  ** Deprecated: defs will be removed in a future version.
  @Api @Axon static Def[] conjuncts()
  {
    defs := AxonContext.cur.defs.findDefs |d| { d.symbol.type.isConjunct }
    return defs.sort
  }

  ** Return declared supertypes of the given def.  The result
  ** is effectively the resolved defs of the "is" meta tag.
  ** Deprecated: defs will be removed in a future version.
  @NoDoc @Api @Axon static Def[] supertypes(Obj d)
  {
    AxonContext.cur.defs.supertypes(def(d))
  }

  ** Return all declared subtypes of the given def.  This is
  ** effectively all defs which have a declared supertype of def.
  ** Feature keys are not included in results.
  ** Deprecated: defs will be removed in a future version.
  @NoDoc @Api @Axon static Def[] subtypes(Obj d)
  {
    AxonContext.cur.defs.subtypes(def(d))
  }

  ** Return if the given def has subtypes.
  ** Deprecated: defs will be removed in a future version.
  @NoDoc @Api @Axon static Bool hasSubtypes(Obj d)
  {
    AxonContext.cur.defs.hasSubtypes(def(d))
  }

  ** Return a flatten list of all supertypes of the given def.  This
  ** list always includes the def itself.   The result represents the
  ** complete set of all defs implemented by the given def.
  ** Deprecated: defs will be removed in a future version.
  @NoDoc @Api @Axon static Def[] inheritance(Obj d)
  {
    AxonContext.cur.defs.inheritance(def(d))
  }

  ** Return list of defs for given association on the parent.
  ** Association define ontological relationships between definitions.
  ** Deprecated: defs will be removed in a future version.
  @NoDoc @Api @Axon static Def[] associations(Obj parent, Obj association)
  {
    AxonContext.cur.defs.associations(def(parent), def(association))
  }

  ** Return list of tags to apply to implement the given def
  ** Deprecated: defs will be removed in a future version.
  @NoDoc @Api @Axon static Def[] implement(Obj d)
  {
    AxonContext.cur.defs.implement(def(d))
  }

  ** Reflect the given subject dict into the list of its implemented `Def[]`
  ** Deprecated: defs will be removed in a future version.
  @NoDoc @Api @Axon static Def[] reflect(Dict dict)
  {
    AxonContext.cur.defs.reflect(dict).defs
  }

  ** Generate a child prototype for the given parent dict.  This call
  ** will automatically apply childrenFlatten tags and parent refs.
  ** Deprecated: defs will be removed in a future version.
  @NoDoc @Api @Axon static Dict proto(Dict parent, Dict proto)
  {
    AxonContext.cur.defs.proto(parent, proto)
  }

  ** Generate a list of children prototypes for the given parent
  ** dict based on all its reflected defs.
  ** Deprecated: defs will be removed in a future version.
  @NoDoc @Api @Axon static Dict[] protos(Dict parent)
  {
    AxonContext.cur.defs.protos(parent)
  }

//////////////////////////////////////////////////////////////////////////
// Func Reflection
//////////////////////////////////////////////////////////////////////////

  ** Given a function name reflect its parameters as rows
  **
  ** Examples:
  **
  **     params(hisRead)
  **     toRadix.params
  @NoDoc @Api @Axon
  static Grid params(Callable fn)
  {
    AxonFuncsUtil.params(AxonContext.cur, fn.params)
  }

  ** Find a top-level function by name or by reference and return its tags.
  ** If not found throw exception or return null based on checked flag.
  **
  ** Example:
  **
  **     func("readAll")
  **     func(readAll)
  @Api @Axon
  static Dict? func(Obj name, Bool checked := true)
  {
    AxonFuncsUtil.func(AxonContext.cur, name, checked)
  }

  ** Find all the top-levels functions in the current project
  ** which match the given filter. If the filter is omitted then
  ** return all the functions declared in the current project.
  ** The function tags are returned.
  **
  ** Examples:
  **
  **     funcs()              // all functions
  **     funcs(sparkRule)     // match filter
  @Api @Axon
  static Grid funcs(Expr filterExpr := Literal.nullVal)
  {
    AxonFuncsUtil.funcs(AxonContext.cur, filterExpr)
  }

  ** Get the current top-level function's tags.
  @Api @Axon
  static Dict curFunc()
  {
    AxonFuncsUtil.curFunc(AxonContext.cur)
  }

//////////////////////////////////////////////////////////////////////////
// Typing
//////////////////////////////////////////////////////////////////////////

  ** Return a string of the given value's type.  No guarantee is made
  ** for the string's format.  Applications must **not** assume any
  ** specific format, this function is for human consumption only.
  @Api @Axon static Str debugType(Obj? val)
  {
    if (val == null) return "null"
    return val.typeof.qname
  }

  ** Return if an object is null
  @Api @Axon static Bool isNull(Obj? val) { val == null }

  ** Return if an object is not null
  @Api @Axon static Bool isNonNull(Obj? val) { val != null }

  ** Return if an object is a list type
  @Api @Axon static Bool isList(Obj? val) { val is List }

  ** Return if an object is a dict type
  @Api @Axon static Bool isDict(Obj? val) { val is Dict }

  ** Return if an object is a grid type
  @Api @Axon static Bool isGrid(Obj? val) { val is Grid }

  ** Return if an object is a grid that conforms to the [history grid shape](fan.haystack::Grid.isHisGrid)
  @Api @Axon static Bool isHisGrid(Obj? val) { val is Grid && ((Grid)val).isHisGrid }

  ** Return if an object is a boolean type
  @Api @Axon static Bool isBool(Obj? val) { val is Bool }

  ** Return if an object is a number type
  @Api @Axon static Bool isNumber(Obj? val) { val is Number }

  ** Return if an object is a number type with a [time unit](fan.haystack::Number.isDuration)
  @Api @Axon static Bool isDuration(Obj? val) { val is Number && ((Number)val).isDuration }

  ** Return if an object is a ref type
  @Api @Axon static Bool isRef(Obj? val) { val is Ref }

  ** Return if an object is a str type
  @Api @Axon static Bool isStr(Obj? val) { val is Str }

  ** Return if an object is a Uri type
  @Api @Axon static Bool isUri(Obj? val) { val is Uri }

  ** Return if an object is a Date type
  @Api @Axon static Bool isDate(Obj? val) { val is Date }

  ** Return if an object is a Time type
  @Api @Axon static Bool isTime(Obj? val) { val is Time }

  ** Return if an object is a DateTime type
  @Api @Axon static Bool isDateTime(Obj? val) { val is DateTime }

  ** Return if an object is a function type
  @Api @Axon static Bool isFunc(Obj? val) { val is Callable }

  ** Return if an object is a span
  @Api @Axon static Bool isSpan(Obj? val) { val is Span }

  ** Return if given string is an Axon keyword
  @Api @Axon static Bool isKeyword(Str val) { Token.isKeyword(val) }

//////////////////////////////////////////////////////////////////////////
// Conversions
//////////////////////////////////////////////////////////////////////////

  ** Convert a number to a hexadecimal string.
  @Api @Axon static Obj? toHex(Number val) { val.toInt.toHex }

  ** Convert a number to its string representation in the given radix (base).
  ** If width is non-null, then leading zeroes are prepended to ensure the
  ** specified width.
  **
  ** Example:
  **
  **     6.toRadix(2) => "110"
  **     255.toRadix(16, 4) => "00ff"
  @Api @Axon static Obj? toRadix(Number val, Number radix, Number? width := null) { val.toInt.toRadix(radix.toInt, width?.toInt) }

  ** Convert an obj to its string representation
  @Api @Axon static Obj? _toStr(Obj? val) { val == null ? "null" : val.toStr }

  ** If val is a list return it, otherwise return `[val]`.
  @Api @Axon static Obj?[] toList(Obj? val) { val as List ?: Obj?[val].toImmutable }

  ** Given an arbitrary object, translate it to a Grid via
  ** [fan.haystack::Etc.toGrid]:
  **   - if grid just return it
  **   - if row in grid of size, return row.grid
  **   - if scalar return 1x1 grid
  **   - if dict return grid where dict is only
  **   - if list of dict return grid where each dict is row
  **   - if list of non-dicts, return one col grid with rows for each item
  **
  ** Example:
  **
  **     // create simple grid with dis,age cols and 3 rows:
  **     [{dis:"Bob", age:30},
  **      {dis:"Ann", age:40},
  **      {dis:"Dan", age:50}].toGrid
  @Api @Axon static Grid toGrid(Obj? val, Dict? meta := null) { Etc.toGrid(val, meta) }

//////////////////////////////////////////////////////////////////////////
// Localization
//////////////////////////////////////////////////////////////////////////

  ** Localize column display names.  For each col which does not have
  ** an explicit dislay name, add a `dis` tag based on the column name.
  ** Also see [fan.haystack::Grid.colsToLocale] and [hx.doc.skyspark::Localization#tags].
  @Api @Axon static Grid colsToLocale(Grid grid) { grid.colsToLocale }

  ** Get the localized string for the given tag name or qualified name.
  ** If the key is formatted as "pod::name" then route to [fan.sys::Env.locale],
  ** otherwise to [fan.haystack::Etc.tagToLocale].
  @Api @Axon static Str toLocale(Str key)
  {
    colons := key.index("::")
    if (colons == null) return Etc.tagToLocale(key)
    pod  := Pod.find(key[0..<colons])
    name := key[colons+2..-1]
    return Env.cur.locale(pod, name)
  }

  ** Evaluate an expression within a specific locale.  This enables
  ** formatting and parsing of localized text using a locale other than
  ** the default for the current context.
  **
  ** Examples:
  **
  **     // format Date in German
  **     localeUse("de", today().format)
  **
  **     // parse Date in German
  **     localeUse("de", parseDate("01 Mär 2021", "DD MMM YYYY"))
  @Api @Axon static Obj? localeUse(Expr locale, Expr expr)
  {
    cx := AxonContext.cur
    loc := AxonFuncsUtil.evalArg(cx, locale, Str#, "locale")
    result := null
    Locale(loc).use { result = expr.eval(cx) }
    return result
  }

//////////////////////////////////////////////////////////////////////////
// Parsing and Formatting
//////////////////////////////////////////////////////////////////////////

  ** Get display string for dict or the given tag:
  **  - if dict is null return "null"
  **  - if `name` is null then return [fan.xeto::Dict.dis]
  **  - if dict is a Row then return [fan.haystack::Row.disOf] or def
  **  - fallback [fan.haystack::Etc.valToDis]
  @Api @Axon static Str dis(Dict? dict, Str? name := null, Str def := "")
  {
    if (dict == null) return "null"
    if (name == null) return dict.dis
    if (dict is Row)
    {
      row := (Row)dict
      col := row.grid.col(name, false)
      if (col == null) return def
      return row.disOf(col) ?: def
    }
    return Etc.valToDis(dict[name], null, true)
  }

  ** Get a relative display name.  If the child display name
  ** starts with the parent, then we can strip that as the
  ** common suffix.  Parent and child must be either a Dict or a Str.
  @Api @Axon static Str relDis(Obj parent, Obj child)
  {
    p := parent is Dict ? ((Dict)parent).dis : (parent as Str ?: throw argTypeErr("relDis", "parent", "Str or Dict", parent))
    c := child is Dict ? ((Dict)child).dis : (child as Str ?: throw argTypeErr("relDis", "child", "Str or Dict", child))
    return Etc.relDis(p, c)
  }

  ** Format an object using the current locale and specified format
  ** pattern.  Formatting patterns follow Fantom toLocale conventions:
  **   - [fan.sys::Bool.toLocale]
  **   - [fan.haystack::Number.toLocale]
  **   - [fan.sys::Date.toLocale]
  **   - [fan.sys::Time.toLocale]
  **   - [fan.sys::DateTime.toLocale]
  ** If `toLocale` method is found, then return `val.toStr`
  **
  ** Examples:
  **
  **      123.456kW.format                 >>  123kW
  **      123.456kW.format("#.0")          >>  123.5kW
  **      today().format("D-MMM-YYYY")     >>  8-Feb-2023
  **      today().format("DDD MMMM YYYY")  >>  8th February 2023
  **      now().format("D-MMM hh:mm")      >>  08-Feb 14:50
  **      now().format("DD/MM/YY k:mmaa")  >>  08/02/23 2:50pm
  @Api @Axon static Str format(Obj? val, Str? pattern := null)
  {
    if (val == null) return "null"
    m := val.typeof.method("toLocale", false)
    if (m == null) return val.toStr
    return m.callOn(val, [pattern])
  }

  ** Parse a Str into a Bool, legal formats are "true" or "false.  If invalid
  ** format and checked is false return null, otherwise throw ParseErr.
  **
  ** Examples:
  **
  **     parseBool("true")
  **     parseBool("bad", false)
  @Api @Axon static Bool? parseBool(Str val, Bool checked := true) { Bool.fromStr(val, checked) }

  ** Parse a Str into a integer number using the specified radix.
  ** If invalid format and checked is false return null, otherwise
  ** throw ParseErr. This string value *cannot* include a unit (see
  ** parseNumber).
  **
  ** Examples:
  **
  **     parseInt("123")
  **     parseInt("afe8", 16)
  **     parseInt("10010", 2)
  @Api @Axon static Number? parseInt(Str val, Number radix := Number.ten, Bool checked := true)
  {
    i := Int.fromStr(val, radix.toInt, checked)
    if (i == null) return null
    return Number(i.toFloat)
  }

  ** Parse a Str into a Float.  Representations for infinity and
  ** not-a-number are "-INF", "INF", "NaN".  If invalid format
  ** and checked is false return null, otherwise throw ParseErr.
  ** This string value *cannot* include a unit (see parseNumber).
  **
  ** Examples:
  **
  **     parseFloat("123.456").format("0.000")
  **     parseFloat("NaN")
  **     parseFloat("INF")
  @Api @Axon static Number? parseFloat(Str val, Bool checked := true)
  {
    f := Float.fromStr(val, checked)
    if (f == null) return null
    return Number(f)
  }

  ** Parse a Str into a number with an option unit.  If invalid
  ** format and checked is false return null, otherwise throw ParseErr.
  ** Also see [parseInt()] and [parseFloat()] to parse basic integers and
  ** floating point numbers without a unit.
  **
  ** Examples:
  **
  **      parseNumber("123")
  **      parseNumber("123kW")
  **      parseNumber("123.567").format("#.000")
  @Api @Axon static Number? parseNumber(Str val, Bool checked := true)
  {
    ch := val.isEmpty ? 0 : val[0]
    if (ch.isDigit || ch == '-' || ch == 'N' || ch == 'I')
    {
      try
        return (Number)ZincReader(val.in).readVal
      catch (Err e) {}
    }
    if (checked) throw ParseErr("Invalid number: $val")
    return null
  }

  ** Parse a string into a Uri instance.  If the string cannot be parsed
  ** into a valid Uri and checked is false then return null, otherwise
  ** throw ParseErr.  This function converts an URI from *standard form*.
  ** Use [uriDecode()] to convert a string from *escaped form*.  See [fan.sys::Uri]
  ** for a detailed discussion on standard and escaped forms.
  **
  ** Examples:
  **
  **     "foo bar".parseUri     >>  `foo bar`
  **     "foo%20bar".uriDecode  >>  `foo bar`
  @Api @Axon static Uri? parseUri(Str val, Bool checked := true)
  {
    Uri.fromStr(val, checked)
  }

  ** Parse a Str into a Date.  If the string cannot be parsed into a valid
  ** Date and checked is false then return null, otherwise throw ParseErr.
  ** See [fan.sys::Date.toLocale] for pattern.
  **
  ** Examples:
  **
  **     parseDate("7-Feb-23", "D-MMM-YY")
  **     parseDate("07/02/23", "DD/MM/YY")
  **     parseDate("7 february 2023", "D MMMM YYYY")
  **     parseDate("230207", "YYMMDD")
  @Api @Axon static Date? parseDate(Str val, Str pattern := "YYYY-MM-DD", Bool checked := true)
  {
    Date.fromLocale(val, pattern, checked)
  }

  ** Parse a Str into a Time.  If the string cannot be parsed into a valid
  ** Time and checked is false then return null, otherwise throw ParseErr.
  ** See [fan.sys::Time.toLocale] for pattern.
  **
  ** Examples:
  **
  **     parseTime("14:30", "h:mm")
  **     parseTime("2:30pm", "k:mma")
  **     parseTime("2:30:00pm", "k:mm:ssa")
  @Api @Axon static Time? parseTime(Str val, Str pattern := "hh:mm:SS", Bool checked := true)
  {
    Time.fromLocale(val, pattern, checked)
  }

  ** Parse a Str into a DateTime.  If the string cannot be parsed into a valid
  ** DateTime and checked is false then return null, otherwise throw ParseErr.
  ** See [fan.sys::DateTime.toLocale] for pattern:
  **
  **     YY     Two digit year             07
  **     YYYY   Four digit year            2007
  **     M      One/two digit month        6, 11
  **     MM     Two digit month            06, 11
  **     MMM    Three letter abbr month    Jun, Nov
  **     MMMM   Full month                 June, November
  **     D      One/two digit day          5, 28
  **     DD     Two digit day              05, 28
  **     DDD    Day with suffix            1st, 2nd, 3rd, 24th
  **     WWW    Three letter abbr weekday  Tue
  **     WWWW   Full weekday               Tuesday
  **     V      One/two digit week of year 1,52
  **     VV     Two digit week of year     01,52
  **     VVV    Week of year with suffix   1st,52nd
  **     h      One digit 24 hour (0-23)   3, 22
  **     hh     Two digit 24 hour (0-23)   03, 22
  **     k      One digit 12 hour (1-12)   3, 11
  **     kk     Two digit 12 hour (1-12)   03, 11
  **     m      One digit minutes (0-59)   4, 45
  **     mm     Two digit minutes (0-59)   04, 45
  **     s      One digit seconds (0-59)   4, 45
  **     ss     Two digit seconds (0-59)   04, 45
  **     SS     Optional seconds (only if non-zero)
  **     f*     Fractional secs trailing zeros
  **     F*     Fractional secs no trailing zeros
  **     a      Lower case a/p for am/pm   a, p
  **     aa     Lower case am/pm           am, pm
  **     A      Upper case A/P for am/pm   A, P
  **     AA     Upper case AM/PM           AM, PM
  **     z      Time zone offset           Z, +03:00 (ISO 8601, XML Schema)
  **     zzz    Time zone abbr             EST, EDT
  **     zzzz   Time zone name             New_York
  **     'xyz'  Literal characters
  **     ''     Single quote literal
  **
  ** Examples:
  **
  **     parseDateTime("2023-02-07 14:30", "YYYY-MM-DD hh:mm")
  **     parseDateTime("2023-02-07 14:30", "YYYY-MM-DD hh:mm", "Paris")
  **     parseDateTime("7/2/23 2:30pm", "D/M/YY k:mma")
  **     parseDateTime("2023-02-07T14:30:00", "YYYY-MM-DD'T'hh:mm:ss")
  @Api @Axon static DateTime? parseDateTime(Str val, Str pattern := "YYYY-MM-DD'T'hh:mm:SS.FFFFFFFFFz zzzz", Str tz := TimeZone.cur.name, Bool checked := true)
  {
    DateTime.fromLocale(val, pattern, TimeZone.fromStr(tz), checked)
  }

  ** Parse a Str into a Ref.  If the string is not a valid Ref identifier
  ** then raise ParseErr or return null based on checked flag.  If the
  ** string has a leading "@", then it is stripped off before parsing.
  **
  ** Examples:
  **
  **     parseRef("abc-123")
  **     parseRef("@abc-123")
  @Api @Axon static Ref? parseRef(Str val, Obj? dis := null, Bool checked := true)
  {
    if (dis is Bool) return Ref.fromStr(val, dis) // signature for 3.0.13 and earlier
    if (dis != null && dis isnot Str) throw argTypeErr("parseRef", "dis", "Str", dis)
    try
    {
      if (val[0] == '@') val = val[1..-1]
      return Ref.make(val, dis)
    }
    catch (Err e)
    {
      if (checked) throw e
      return null
    }
  }

  ** Parse a Str into a Symbol.  If the string is not a valid Symbol
  ** identifier then raise ParseErr or return null based on checked flag.
  ** The string must *not* include a leading "^".
  **
  ** Examples:
  **
  **     parseSymbol("func:now")
  @Api @Axon static Symbol? parseSymbol(Str val, Bool checked := true)
  {
    Symbol.fromStr(val, checked)
  }

  ** Parse a filter string into a [Filter](fan.haystack::Filter) instance.
  ** The resulting filter can then be used with [sys.api::read()], [sys.api::readAll()],
  ** [filter()], or [filterToFunc()].
  **
  ** Example:
  **
  **     str: "point and kw"
  **     readAll(parseFilter(str))
  @Api @Axon static Obj? parseFilter(Str val, Bool checked := true)
  {
    Filter.fromStr(val, checked)
  }

  ** Parse a search string into a [Filter](fan.haystack::Filter) instance.
  ** The resulting filter can then be used with [sys.api::read()], [sys.api::readAll()],
  ** [filter()], or [filterToFunc()].
  **
  ** The search string is one of the following free patterns:
  **  - `*<glob>*` case insensitive glob with ? and * wildcards (default)
  **  - `re:<regex>` regular expression
  **  - `f:<filter>` haystack filter
  **
  ** See [hx.doc.fresco::Nav#searching] for additional details on search syntax.
  **
  ** Examples:
  **
  **     readAll(parseSearch("RTU-1"))
  **     readAll(point).filter(parseSearch("RTU* Fan"))
  @Api @Axon static Filter parseSearch(Str val)
  {
    Filter.search(val)
  }

  ** Convert a [filter](doc.xeto::Filters) expression to a function
  ** which maybe used with [findAll()] or [find()].  The returned function
  ** accepts one Dict parameter and returns true/false if the
  ** Dict is matched by the filter.  Also see [filter()] and [parseFilter()].
  **
  ** Examples:
  **
  **     // filter for dicts with 'equip' tag
  **     list.findAll(filterToFunc(equip))
  **
  **     // filter rows with an 'area' tag over 10,000
  **     grid.findAll(filterToFunc(area > 10_000))
  @Api @Axon static Callable filterToFunc(Expr filterExpr)
  {
    cx := AxonContext.cur
    filter := filterExpr.evalToFilter(cx)
    return FilterCallable(filter)
  }

  ** Return a const copy of a func so it may be stored in dicts, lists, and grids.
  ** Lambdas are closures over the scope they are evaluated in and are not
  ** immutable.  The const copy snapshots the current values of the
  ** variables in its scope.  Variables which cannot be made immutable,
  ** such as other lambdas, raise an error if used by the func.  Captured
  ** variables cannot be assigned, but the func may define its own local
  ** variables.  Top-level funcs are returned as is.
  **
  ** Examples:
  **
  **     // store a func in a dict
  **     {stage: toConst(groups => groups[1].parseNumber)}
  **
  **     // snapshot captured variable
  **     do
  **       limit: 100
  **       {check: toConst(x => x > limit)}
  **     end
  @Api @Axon static Callable toConst(Callable fn) { fn.toConst }

  ** Parse a Str into a standardized unit name.  If the val is not
  ** a valid unit name from the standard database then return null
  ** or raise exception based on checked flag.
  **
  ** Examples:
  **
  **     parseUnit("%")
  **     parseUnit("percent")
  @Api @Axon static Str? parseUnit(Str val, Bool checked := true)
  {
    return Unit.fromStr(val, checked)?.symbol
  }

  ** Construct decoded [fan.haystack::XStr] instance
  @Api @Axon static Obj xstr(Str type, Str val) { XStr.decode(type, val) }

//////////////////////////////////////////////////////////////////////////
// Case Conversion / Character stuff
//////////////////////////////////////////////////////////////////////////

  ** Convert a char number or str to ASCII upper case.
  ** Also see [lower()] and [capitalize()].
  **
  ** Examples:
  **
  **     upper("cat")      >> "CAT"
  **     upper("Cat")      >> "CAT"
  **     upper(97).toChar  >> "A"
  @Api @Axon static Obj? upper(Obj val)
  {
    if (val is Str) return ((Str)val).upper
    if (val is Number) return ((Number)val).upper
    throw argTypeErr("upper", "val", "Str or Number", val)
  }

  ** Convert a char number or str to ASCII lower case.
  ** Also see [upper()] and [decapitalize()].
  **
  ** Examples:
  **
  **     lower("CAT")      >>  "cat"
  **     lower("Cat")      >>  "cat"
  **     lower(65).toChar  >>  "a"
  @Api @Axon static Obj? lower(Obj val)
  {
    if (val is Str) return ((Str)val).lower
    if (val is Number) return ((Number)val).lower
    throw argTypeErr("lower", "val", "Str or Number", val)
  }

  ** Is number is whitespace char: space \t \n \r \f
  **
  ** Examples:
  **
  **     isSpace("x".get(0))   >>  false
  **     isSpace(" ".get(0))   >>  true
  **     isSpace("\n".get(0))  >>  true
  @Api @Axon static Bool isSpace(Number num) { num.toInt.isSpace }

  ** Is number an ASCII alpha char: isUpper||isLower
  **
  ** Examples:
  **
  **     isAlpha("A".get(0))  >>  true
  **     isAlpha("a".get(0))  >>  true
  **     isAlpha("8".get(0))  >>  false
  **     isAlpha(" ".get(0))  >>  false
  **     isAlpha("Ã".get(0))  >>  false
  @Api @Axon static Bool isAlpha(Number num) { num.toInt.isAlpha }

  ** Is number an ASCII alpha-numeric char: isAlpha||isDigit
  **
  ** Examples:
  **
  **     isAlphaNum("A".get(0))  >>  true
  **     isAlphaNum("a".get(0))  >>  true
  **     isAlphaNum("8".get(0))  >>  true
  **     isAlphaNum(" ".get(0))  >>  false
  **     isAlphaNum("Ã".get(0))  >>  false
  @Api @Axon static Bool isAlphaNum(Number num) { num.toInt.isAlphaNum }

  ** Is number an ASCII uppercase alphabetic char: A-Z
  **
  ** Examples:
  **
  **     isUpper("A".get(0))  >>  true
  **     isUpper("a".get(0))  >>  false
  **     isUpper("5".get(0))  >>  false
  @Api @Axon static Bool isUpper(Number num) { num.toInt.isUpper }

  ** Is number an ASCII lowercase alphabetic char: a-z
  **
  ** Examples:
  **
  **     isUpper("a".get(0))  >>  true
  **     isUpper("A".get(0))  >>  false
  **     isUpper("5".get(0))  >>  false
  @Api @Axon static Bool isLower(Number num) { num.toInt.isLower }

  ** Is number a digit in the specified radix.  A decimal radix of
  ** ten returns true for 0-9.  A radix of 16 also returns true
  ** for a-f and A-F.
  **
  ** Examples:
  **
  **     isDigit("5".get(0))      >>  true
  **     isDigit("A".get(0))      >>  false
  **     isDigit("A".get(0), 16)  >>  true
  @Api @Axon static Bool isDigit(Number num, Number radix := Number.ten) { num.toInt.isDigit(radix.toInt) }

  ** Convert a unicode char number into a single char string
  **
  ** Examples:
  **
  **     toChar(65)   >>  "A"
  @Api @Axon static Str toChar(Number num) { num.toInt.toChar }

//////////////////////////////////////////////////////////////////////////
// Str
//////////////////////////////////////////////////////////////////////////

  ** Split a string by the given separator and trim whitespace.
  ** If `sep` is null then split by any whitespace char; otherwise
  ** it must be exactly one char long.  See [fan.sys::Str.split] for detailed
  ** behavior.
  **
  ** Options:
  **   - noTrim: disable auto-trim of whitespace from start and end of tokens
  **
  ** Examples:
  **
  **     "a b c".split                   >>  ["a", "b", "c"]
  **     "a,b,c".split(",")              >>  ["a", "b", "c"]
  **     "a, b, c".split(",")            >>  ["a", "b", "c"]
  **     "a, b, c".split(",", {noTrim})  >>  ["a", " b", " c"]
  @Api @Axon static Obj? split(Str val, Str? sep := null, Dict? opts := null)
  {
    if (sep == null) return val.split
    if (sep.size != 1) throw ArgErr("Split string must be one char: $sep.toCode")
    if (opts == null) opts = Etc.dict0
    trim := opts.missing("noTrim")
    return val.split(sep[0], trim)
  }

  ** Split a string into lines.  Lines end with "\n", "\r\n", or "\r"
  ** and are not trimmed.
  **
  ** Examples:
  **
  **     "a\n b\r\nc".splitLines  >>  ["a", " b", "c"]
  @Api @Axon static Obj? splitLines(Str val) { val.splitLines }

  ** Return this string with the first character converted to
  ** uppercase.  The case conversion is for ASCII only.
  ** Also see [decapitalize()] and [upper()].
  **
  ** Examples:
  **
  **     capitalize("apple")  >>  "Apple"
  @Api @Axon static Str capitalize(Str val) { val.capitalize }

  ** Return this string with the first character converted to
  ** lowercase.  The case conversion is for ASCII only.
  ** Also see [capitalize()] and [lower()].
  **
  ** Examples:
  **
  **     decapitalize("Apple") >> "apple"
  @Api @Axon static Str decapitalize(Str val) { val.decapitalize }

  ** Trim whitespace from the beginning and end of the string.  For the purposes
  ** of this function, whitespace is defined as any character equal to or less
  ** than the 0x20 space character (including ` `, `\r`, `\n`, and `\t`).
  **
  ** Examples:
  **
  **     " abc ".trim   >>  "abc"
  **     "abc".trim     >>  "abc"
  @Api @Axon static Str trim(Str val) { val.trim }

  ** Trim whitespace only from the beginning of the string.
  ** See [trim()] for definition of whitespace.
  **
  ** Examples:
  **
  **     " abc ".trimStart  >>  "abc "
  **     "abc".trimStart    >>  "abc"
  @Api @Axon static Str trimStart(Str val) { val.trimStart }

  ** Trim whitespace only from the end of the string.
  ** See [trim()] for definition of whitespace.
  **
  ** Examples:
  **
  **     " abc ".trimEnd  >>  " abc"
  **     "abc".trimEnd    >>  "abc"
  @Api @Axon static Str trimEnd(Str val)  { val.trimEnd }

  ** Return if Str starts with the specified Str.
  **
  ** Examples:
  **
  **     "hi there".startsWith("hi")   >>  true
  **     "hi there".startsWith("foo")  >>  false
  @Api @Axon static Bool startsWith(Str val, Str sub) { val.startsWith(sub) }

  ** Return if Str ends with the specified Str.
  **
  ** Examples:
  **
  **     "hi there".endsWith("there")   >>  true
  **     "hi there".endsWith("hi")      >>  false
  @Api @Axon static Bool endsWith(Str val, Str sub) { val.endsWith(sub) }

  ** String replace of all occurrences of `from` with `to`.
  ** All three parameters must be strings.
  **
  ** Examples:
  **
  **     "hello".replace("hell", "t")  >>  "to"
  **     "aababa".replace("ab", "-")   >>  "a--a"
  @Api @Axon static Str replace(Str val, Str from, Str to) { val.replace(from, to) }

  ** Pad string to the left.  If size is less than width, then
  ** add the given char to the left to achieve the specified width.
  **
  ** Examples:
  **
  **     "3".padl(3, "0")    >>  "003"
  **     "123".padl(2, "0")  >>  "123"
  @Api @Axon static Str padl(Str val, Number width, Str char := " ") { val.padl(width.toInt, char[0]) }

  ** Pad string to the right.  If size is less than width, then add
  ** the given char to the left to acheive the specified with.
  **
  ** Examples:
  **
  **     "xyz".padr(2, ".")  >>  "xyz"
  **     "xyz".padr(5, "-")  >>  "xyz--"
  @Api @Axon static Str padr(Str val, Number width, Str char := " ") { val.padr(width.toInt, char[0]) }

  ** Concatenate a list of items into a string.
  **
  ** Examples:
  **
  **     [1, 2, 3].concat       >>  "123"
  **     [1, 2, 3].concat(",")  >>  "1,2,3"
  @Api @Axon static Str concat(List list, Str sep := "") { list.join(sep) }

//////////////////////////////////////////////////////////////////////////
// Regex
//////////////////////////////////////////////////////////////////////////

  ** Return if regular expression matches entire region of `s`.
  ** See [AxonUsage](hx.doc.haxall::AxonUsage#regex-examples).
  **
  ** Examples:
  **
  **     reMatches(r"\d+", "x123y")  >>  false
  **     reMatches(r"\d+", "123")    >>  true
  @Api @Axon static Bool reMatches(Obj regex, Str s)
  {
    AxonContext.cur.toRegex("reMatches", regex).matches(s)
  }

  ** Find the first match of regular expression in `s`
  ** or return null if no matches.
  ** See [AxonUsage](hx.doc.haxall::AxonUsage#regex-examples).
  **
  ** Examples:
  **
  **     reFind(r"\d+", "x123y")  >>  "123"
  **     reFind(r"\d+", "xyz")    >>  null
  @Api @Axon static Str? reFind(Obj regex, Str s)
  {
    m := AxonContext.cur.toRegex("reFind", regex).matcher(s)
    if (!m.find) return null
    return m.group
  }

  ** Find all matches of the regular expression in `s`.
  ** Returns an empty list of there are no matches.
  **
  ** Examples:
  **
  **     reFindAll(r"-?\d+\.?\d*", "foo, 123, bar, 456.78, -9, baz")
  **       >> ["123", "456.78", "-9"]
  **     reFindAll(r"\d+", "foo, bar, baz")
  **       >> [,]
  @Api @Axon static Str[] reFindAll(Obj regex, Str s)
  {
    m   := AxonContext.cur.toRegex("reFindAll", regex).matcher(s)
    acc := Str[,]
    while (m.find) acc.add(m.group)
    return acc
  }

  ** Return a list of the substrings captured by matching the given
  ** regular operation against `s`.  Return null if no matches.  The
  ** first item in the list is the entire match, and each additional
  ** item is matched to `()` arguments in the regex pattern.
  ** See [AxonUsage](hx.doc.haxall::AxonUsage#regex-examples).
  **
  ** Examples:
  **
  **     re: r"(RTU|AHU)-(\d+)"
  **     reGroups(re, "AHU")    >> null
  **     reGroups(re, "AHU-7")  >> ["AHU-7", "AHU", "7"]
  @Api @Axon static Obj? reGroups(Obj regex, Str s)
  {
    m := AxonContext.cur.toRegex("reGroups", regex).matcher(s)
    if (!m.find) return null
    groups := [,]
    for (i:=0; i<=m.groupCount; ++i) groups.add(m.group(i))
    return groups
  }

//////////////////////////////////////////////////////////////////////////
// Uri
//////////////////////////////////////////////////////////////////////////

  ** Get the scheme of a Uri as a string or null
  @Api @Axon static Str? uriScheme(Uri val) { val.scheme }

  ** Get the host Uri as a string or null
  @Api @Axon static Str? uriHost(Uri val) { val.host }

  ** Get the port of a Uri as a Number or null
  @Api @Axon static Number? uriPort(Uri val) { val.port == null ? null : Number(val.port.toFloat) }

  ** Get the name Str of a Uri (last item in path).
  @Api @Axon static Str? uriName(Uri val) { val.name }

  ** Get the path segments of a Uri as a list of Strs.
  @Api @Axon static Obj? uriPath(Uri val) { val.path }

  ** Get the path a Uri as a string.
  @Api @Axon static Str? uriPathStr(Uri val) { val.pathStr }

  ** Get the basename (last name in path without extension) of a Uri as a string.
  @Api @Axon static Str? uriBasename(Uri val) { val.basename }

  ** Get the URI extension of a Uri as a string or null.
  @Api @Axon static Str? uriExt(Uri val) { val.ext }

  ** Return if the URI path ends in a slash.
  @Api @Axon static Bool uriIsDir(Uri val) { val.isDir }

  ** Return if the fragment identifier portion of the a URI after hash symbol
  @Api @Axon static Str? uriFrag(Uri val) { val.frag }

  ** Return if the query portion of the a URI after question mark
  @Api @Axon static Str? uriQueryStr(Uri val) { val.queryStr }

  ** Adding trailing slash to the URI.  See [fan.sys::Uri.plusSlash]
  @Api @Axon static Uri uriPlusSlash(Uri val) { val.plusSlash }

  ** Return the percent encoded string for this Uri according to RFC 3986.
  ** Each section of the Uri is UTF-8 encoded into octects and then percent
  ** encoded according to its valid character set. Spaces in the query
  ** section are encoded as `+`.
  **
  ** Examples:
  **
  **     `foo bar`.uriEncode  >>  "foo%20bar"
  @Api @Axon static Str uriEncode(Uri val) { val.encode }

  ** Parse an ASCII percent encoded string into a Uri according to RFC 3986.
  ** All %HH escape sequences are translated into octects, and then the octect
  ** sequence is UTF-8 decoded into a Str. The `+` character in the query section
  ** is unescaped into a space. If checked if true then throw ParseErr if the
  ** string is a malformed URI or if not encoded correctly, otherwise return
  ** null.  Use [parseUri()] to parse from standard form.  See [fan.sys::Uri] for
  ** a detailed discussion on standard and encoded forms.
  **
  ** Examples:
  **
  **     "foo bar".parseUri     >>  `foo bar`
  **     "foo%20bar".uriDecode  >>  `foo bar`
  @Api @Axon static Uri uriDecode(Str val, Bool checked := true) { Uri.decode(val, checked) }

//////////////////////////////////////////////////////////////////////////
// Ref
//////////////////////////////////////////////////////////////////////////

  ** Generate a new unique Ref identifier
  @Api @Axon static Ref refGen() { Ref.gen }

  ** Given a ref return [fan.xeto::Ref.dis]
  @Api @Axon static Str refDis(Ref ref) { ref.dis }

  ** Given an absolute ref, return its project name.  If the ref
  ** is not formatted as "p:proj:r:xxx", then raise an exception or
  ** return null based on the checked flag:
  **
  ** Examples:
  **
  **      refProjName(@p:demo:r:xxx)   >>  "demo"
  **      refProjName(@r:xxx)          >>  raises exception
  **      refProjName(@r:xxx, false)   >>  null
  @Api @Axon static Str? refProjName(Ref ref, Bool checked := true)
  {
    if (ref.isProjRec) return ref.segs[0].body
    if (checked) throw ArgErr("Ref is not project record: $ref.toCode")
    return null
  }

//////////////////////////////////////////////////////////////////////////
// Coord
//////////////////////////////////////////////////////////////////////////

  ** Construct a Coord from two Numbers in decimal degrees
  @Api @Axon static Coord coord(Number lat, Number lng) { Coord(lat.toFloat, lng.toFloat) }

  ** Latitude of a Coord as a Number
  @Api @Axon static Number coordLat(Coord coord) { Number(coord.lat) }

  ** Longitude of a Coord as a Number
  @Api @Axon static Number coordLng(Coord coord) { Number(coord.lng) }

  ** Compute the great-circle distance between two Coords.
  ** The result is a distance in meters using the haversine forumula.
  @Api @Axon static Number coordDist(Coord c1, Coord c2) { Number(c1.dist(c2), Unit("m")) }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  ** Return timestamp of the current namespace
  @NoDoc @Api @Axon static DateTime nsTimestamp()
  {
    AxonContext.cur.ns.ts
  }

  ** Do nothing no-op
  @NoDoc @Api @Axon
  static Obj? noop() { "noop" }

  ** Write the str represenation of `x` to stdout and return `x`.
  @Api @Axon { admin = true }
  static Obj? _echo(Obj? x) { s := x?.toStr ?: "null"; echo(s); return s }

  ** Dump respresentation of `x` standard out.  Return `x` as result.
  @NoDoc @Api @Axon { admin = true }
  static Obj? dump(Obj? x)
  {
    m := x?.typeof?.method("dump", false)
    if (m != null) m.call(x)
    else echo(x)
    return x
  }

  ** Evaluate an Axon string expression.  The evaluation happens in a new
  ** scope and does not have access to the current scope of local variables.
  ** Also see [call()] and [toAxonCode()].
  **
  ** Examples:
  **
  **     eval("2 + 2")
  **     eval("now()")
  @Api @Axon
  static Obj? eval(Str expr)
  {
    AxonContext.cur.eval(expr)
  }

  ** Evaluate an Axon string expression to a function.  Typically the
  ** expression is just a function name, but it can be any expression
  ** that evaluates to a function.  Raise an exception if the expression
  ** does not evaluate to a function. Note this call does evalute the
  ** given expression in the runtime, so it must be used with caution - never
  ** use it with a string from a non-trusted origin.
  **
  ** Examples:
  **
  **     evalToFunc("now").call
  **     evalToFunc("(x, y)=>x+y").call([3, 4])
  **     (evalToFunc("(x, y)=>x+y"))(3, 4)
  **     evalToFunc("""replace(_, "x", "_")""").call(["xyz"])
  @Api @Axon
  static Callable evalToFunc(Str expr)
  {
    AxonContext.cur.evalToFunc(expr)
  }

  ** Evaluate an expression as Axon or a readAll filter
  @NoDoc @Api @Axon
  static Obj? evalOrReadAll(Str expr)
  {
    if (expr.isEmpty) return null
    return AxonContext.cur.evalOrReadAll(expr)
  }

  ** Reflectively call a function with the given arguments.  The func
  ** may be a Str name or an expression that evaluates to a function.
  ** Args is a positional list for each argument.  Examples:
  **
  **     call("today")
  **     call("replace", ["hi there", "hi", "hello"])
  **     call("parseDate", ["2021-03-15"])
  **     call("parseDate", ["15-Mar-21", "DD-MMM-YY"])
  **     call(parseDate, ["15-Mar-21", "DD-MMM-YY"])
  **     call(parseDate(_, "DD-MMM-YY"), ["15-Mar-21"])
  @Api @Axon
  static Obj? call(Obj func, Obj?[]? args := null)
  {
    cx := AxonContext.cur
    fn := toCallable(cx, "call", func)
    if (args == null) args = Obj#.emptyList
    return fn.call(cx, args, FileLoc("call"))
  }


  ** Reflectively call a function with arguments by name.  The func
  ** may be a Str name or an expression that evaluates to a function.
  ** Args a dict with the arguments keyed by name.  Note that null might
  ** indicate an actual null argument or a fallback to a default value.
  ** So any arguments are null, the pass a value for argument.  Examples:
  **
  **     callByName("parseDate", {val:"01-02-03", pattern:"DD-MM-YY"})
  **     callByName(parseDate, {val:"01-02-03", pattern:"DD-MM-YY"})
  **
  ** *Note that parameter names might change between releases.*
  ** Func by name or Callable
  private static Callable toCallable(AxonContext cx, Str name, Obj func)
  {
    if (func is Str) return cx.resolveTopFn(func)
    return func as Callable ?: throw argTypeErr(name, "func", "Str or Func", func)
  }

  @Api @Axon
  static Obj? callByName(Obj func, Dict args)
  {
    cx := AxonContext.cur
    fn := toCallable(cx, "callByName", func)

    // map to args list
    params := fn.params
    argsList := params.map |p| { args[p.name] }

    // assume any trailing nulls are defaults
    for (i := argsList.size-1; i>=0; --i)
    {
      if (argsList[i] == null && params[i].hasDef)
        argsList.removeAt(-1)
      else
        break
    }

    return fn.call(cx, argsList, FileLoc("callByName"))
  }

  ** Convert a scalar, list, or dict value to its Axon code representation.
  ** Examples:
  **
  **     toAxonCode(123)        =>   "123"
  **     toAxonCode([1, 2, 3])  =>   "[1, 2, 3]"
  **     toAxonCode({x:123})    =>   "{x:123}"
  @Api @Axon static Obj? toAxonCode(Obj? val) { Etc.toAxon(val) }

  ** Parse Axon source code into an abstract syntax tree modeled as a
  ** tree of dicts.  Each node has a `type` tag which specified the node type.
  ** Common AST shapes:
  **
  **      123    =>  {type:"literal", val:123}
  **      a      =>  {type:"var", name:"a"}
  **      not a  =>  {type:"not", operand:{type:"var", name:"a"}}
  **      a + b  =>  {type:"add", lhs:{type:"var", name:"a"}, rhs:{type:"var", name:"b"}}
  **
  ** NOTE: the keys and structure of the AST is subject to change over time.
  @Api @Axon static Dict parseAst(Str src)
  {
    AxonContext.cur.parse(src).encode
  }

  ** Dump current context stack to standard out.
  ** Pass `{vars}` for options to include variables in scope.
  @NoDoc @Api @Axon { admin = true }
  static Obj? trace(Dict? opts := null)
  {
    cx := AxonContext.cur
    str := cx.traceToStr(cx.curFunc?.loc ?: FileLoc.unknown, opts)
    echo(str)
    return str
  }

  ** Dump current context stack to a grid
  @NoDoc @Api @Axon { admin = true }
  static Grid traceToGrid(Dict? opts := null)
  {
    cx := AxonContext.cur
    return cx.traceToGrid(cx.curFunc?.loc ?: FileLoc.unknown, opts)
  }

  ** Given an axon expression, validate the syntax.  If there are no errors
  ** then return an empty grid.  If there are errors then return a grid
  ** with the "err" tag and a "line" and "dis" column for each error found.
  @NoDoc @Api @Axon static Grid checkSyntax(Str src)
  {
    try
    {
      Parser(src.in, FileLoc("checkSyntax")).parseTopWithParams("checkSyntax")
      return Etc.makeEmptyGrid
    }
    catch (SyntaxErr e)
    {
      meta := ["err":Marker.val, "dis":"Syntax errors"]
      row  := ["line":Number.makeInt(e.loc.line), "dis": e.msg]
      return Etc.makeMapGrid(meta, row)
    }
    catch (Err e)
    {
      e.trace
      meta := ["err":Marker.val, "dis":"Parser failed"]
      row  := ["line":Number.makeInt(1), "dis": "Parser failed: $e.msg"]
      return Etc.makeMapGrid(meta, row)
    }
  }

//////////////////////////////////////////////////////////////////////////
// Private
//////////////////////////////////////////////////////////////////////////

  ** ArgErr for an arg that does not fit
  @NoDoc static ArgErr argTypeErr(Str func, Str param, Str expect, Obj? val) { ArgErr(FantomFn.argMsg(func, param, expect, val)) }

  ** ArgErr for a callback result that does not fit
  @NoDoc static ArgErr fnReturnErr(Str func, Str expect, Obj? val) { ArgErr(FantomFn.fnReturnMsg(func, expect, val)) }

  private const static Unit unitYear  := Unit("year")
  private const static Unit unitMo    := Unit("mo")
  private const static Unit unitWeek  := Unit("week")
  private const static Unit unitDay   := Unit("day")
  private const static Unit unitHour  := Unit("h")
  private const static Unit unitMin   := Unit("min")
  private const static Unit unitSec   := Unit("s")
}


//
// Copyright (c) 2026, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   2 Dec 2026  Brian Frank  Creation
//

using xeto
using haystack

**
** NavItem is an item of the navigation tree which a lib declares as
** an instance of the `pi::NavItem` spec.  It is what the lib wrote:
** it does not know what it is under nor what is under it.
**
** The `id` is the id of the instance, whose name always starts with
** "nav-".  The `text`, `icon` and `color`
** are those declared, or default to those of a spec: the `of` of a
** folder of recs, or the spec named by the sni of a link such as
** "/db/ph::Site".
**
** See `PiNav` to look up the items of a namespace.
**
@Js
const mixin NavItem : Item
{
  ** Markers of the folders this item may be in, or empty if none
  abstract Dict under()

  ** Spec of the recs this item is under, or null if it is placed
  ** by `under`
  abstract Spec? on()

  ** Rank among the items it is shown with, lowest first, or null
  abstract Int? order()
}

**************************************************************************
** NavLink
**************************************************************************

**
** NavLink is a place to go to.  Its `sni` is where it goes.  A link
** placed by `on` has a relative sni, which is added to the sni of the
** rec it is under.
**
@Js
const mixin NavLink : NavItem
{
}

**************************************************************************
** NavFolder
**************************************************************************

**
** NavFolder is a container of items or of recs.  It selects its
** children of the type `of` with `via` and `filter`.
**
@Js
const mixin NavFolder : NavItem
{
  ** Type of the children: a NavItem type to select the items which
  ** libs declare, or the spec of the recs to read
  abstract Spec of()

  ** Return if the children are recs, not the items which libs declare
  abstract Bool isRecs()

  ** Name of the ref tag of a child rec which points at the rec this
  ** folder is under, or null
  abstract Str? via()

  ** Filter the children must match, applied after `of` and `via`,
  ** or null
  abstract Filter? filter()
}

**************************************************************************
** PiNav
**************************************************************************

**
** PiNav is the index of the nav items which the libs of a namespace
** declare.  See `PiEnv.nav`.
**
@Js
const mixin PiNav
{
  ** Every item, sorted by id
  abstract NavItem[] items()

  ** Look up an item by the id of its instance
  abstract NavItem? item(Ref id, Bool checked := true)
}

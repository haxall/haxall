//
// Copyright (c) 2026, Brian Frank
// Licensed under the Academic Free License version 3.0
//
// History:
//   22 Jul 2026  Brian Frank  Creation
//

using xeto
using xetom

**
** GenFanTest verifies end-to-end generation of comp get/set slots
** using in-memory source against installed hx.comps specs.
**
class GenFanTest : Test
{

  ** Stale doc and signature are regenerated in place
  Void testUpdate()
  {
    src := [
      "using xeto",
      "",
      "** stale type doc",
      "@Gen",
      "abstract class Logic : HxComp",
      "{",
      "  ** stale slot doc",
      "  @Gen virtual Str? out() { get(\"wrong\") }",
      "}",
      ]
    expect := [
      "using xeto",
      "",
      "**",
      "** The base spec for all logic components",
      "**",
      "@Gen",
      "abstract class Logic : HxComp",
      "{",
      "  ** The computed value",
      "  @Gen virtual StatusBool? out() { get(\"out\") }",
      "}",
      ]
    verifyGen(src, expect)
  }

  ** Missing spec slots are inserted after the last slot
  Void testInsert()
  {
    src := [
      "@Gen",
      "class SineWave : HxComp",
      "{",
      "  ** The computed sine wave",
      "  @Gen virtual StatusNumber out() { get(\"out\") }",
      "",
      "  new make() {}",
      "}",
      ]
    expect := [
      "**",
      "** The output of this component generates a sine wave.",
      "**",
      "@Gen",
      "class SineWave : HxComp",
      "{",
      "  ** The computed sine wave",
      "  @Gen virtual StatusNumber out() { get(\"out\") }",
      "",
      "  ** The amount of time it takes to output one complete cycle",
      "  @Gen virtual Duration period { get {get(\"period\")} set {setUnchecked(\"period\", it)} }",
      "",
      "  ** The height of the sine wave from its lowest to highest point",
      "  @Gen virtual Float amplitude { get {get(\"amplitude\")} set {setUnchecked(\"amplitude\", it)} }",
      "",
      "  ** The distance from zero that the sine wave's amplitude is shifted",
      "  @Gen virtual Float offset { get {get(\"offset\")} set {setUnchecked(\"offset\", it)} }",
      "",
      "  ** How frequently to compute the sine wave",
      "  @Gen virtual Duration freq { get {get(\"freq\")} set {setUnchecked(\"freq\", it)} }",
      "",
      "  new make() {}",
      "}",
      ]
    verifyGen(src, expect)
  }

  ** Slots no longer declared by the spec are removed with
  ** one adjacent blank line swallowed
  Void testDelete()
  {
    // trailing slot removed with its preceding blank line
    src := [
      "**",
      "** Computes the logical negation of its input. An invalid input is false.",
      "**",
      "@Gen",
      "class Not : Logic",
      "{",
      "  @Gen virtual StatusBool? in() { get(\"in\") }",
      "",
      "  @Gen virtual Str? bogus() { get(\"bogus\") }",
      "}",
      ]
    expect := [
      "**",
      "** Computes the logical negation of its input. An invalid input is false.",
      "**",
      "@Gen",
      "class Not : Logic",
      "{",
      "  @Gen virtual StatusBool? in() { get(\"in\") }",
      "}",
      ]
    verifyGen(src, expect)

    // first slot removed with its following blank line
    src = [
      "**",
      "** Computes the logical negation of its input. An invalid input is false.",
      "**",
      "@Gen",
      "class Not : Logic",
      "{",
      "  @Gen virtual Str? bogus() { get(\"bogus\") }",
      "",
      "  @Gen virtual StatusBool? in() { get(\"in\") }",
      "}",
      ]
    expect = [
      "**",
      "** Computes the logical negation of its input. An invalid input is false.",
      "**",
      "@Gen",
      "class Not : Logic",
      "{",
      "  @Gen virtual StatusBool? in() { get(\"in\") }",
      "}",
      ]
    verifyGen(src, expect)
  }

  ** Middle slot removed leaves single blank between neighbors
  Void testDeleteMiddle()
  {
    src := [
      "**",
      "** The output of this component generates a sine wave.",
      "**",
      "@Gen",
      "class SineWave : HxComp",
      "{",
      "  ** The computed sine wave",
      "  @Gen virtual StatusNumber out() { get(\"out\") }",
      "",
      "  ** bogus doc",
      "  @Gen virtual Str? bogus() { get(\"bogus\") }",
      "",
      "  ** The amount of time it takes to output one complete cycle",
      "  @Gen virtual Duration period { get {get(\"period\")} set {setUnchecked(\"period\", it)} }",
      "",
      "  ** The height of the sine wave from its lowest to highest point",
      "  @Gen virtual Float amplitude { get {get(\"amplitude\")} set {setUnchecked(\"amplitude\", it)} }",
      "",
      "  ** The distance from zero that the sine wave's amplitude is shifted",
      "  @Gen virtual Float offset { get {get(\"offset\")} set {setUnchecked(\"offset\", it)} }",
      "",
      "  ** How frequently to compute the sine wave",
      "  @Gen virtual Duration freq { get {get(\"freq\")} set {setUnchecked(\"freq\", it)} }",
      "}",
      ]
    expect := src.dup
    expect.removeRange(8..10)
    verifyGen(src, expect)
  }

  ** Dict specs generate abstract getters via temp lib
  Void testDict()
  {
    xeto := [
      "// Group config for testing",
      "TestGroup: Dict {",
      "  // Display name",
      "  dis: Str",
      "",
      "  // Optional icon",
      "  icon: Str?",
      "",
      "  // List of tags",
      "  tags: List? <of: Str>",
      "}",
      "",
      "// Settings config for testing",
      "TestWrap: Dict {",
      "  // Display name",
      "  dis: Str",
      "}",
      ].join("\n")
    src := [
      "@Gen",
      "const mixin TestGroup : Dict",
      "{",
      "  @Gen virtual Str dis() { get(\"dis\") }",
      "}",
      "",
      "@Gen",
      "const class TestWrap : WrapDict",
      "{",
      "}",
      ].join("\n")
    expect := [
      "**",
      "** Group config for testing",
      "**",
      "@Gen",
      "const mixin TestGroup : Dict",
      "{",
      "  ** Display name",
      "  @Gen virtual Str dis() { get(\"dis\") }",
      "",
      "  ** Optional icon",
      "  @Gen abstract Str? icon()",
      "",
      "  ** List of tags",
      "  @Gen abstract Str[]? tags()",
      "}",
      "",
      "**",
      "** Settings config for testing",
      "**",
      "@Gen",
      "const class TestWrap : WrapDict",
      "{",
      "  ** Display name",
      "  @Gen virtual Str dis() { get(\"dis\") }",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)
  }

  ** Required markers are never generated since they are always
  ** present; optional markers generate a Bool has check
  Void testMarker()
  {
    xeto := [
      "// Marker config for testing",
      "TestMarker: Dict {",
      "  // Required marker",
      "  hot: Marker",
      "",
      "  // Optional marker",
      "  cold: Marker?",
      "",
      "  // Not a marker",
      "  dis: Str",
      "}",
      ].join("\n")
    src := [
      "@Gen",
      "const class TestMarker : WrapDict",
      "{",
      "}",
      ].join("\n")
    expect := [
      "**",
      "** Marker config for testing",
      "**",
      "@Gen",
      "const class TestMarker : WrapDict",
      "{",
      "  ** Optional marker",
      "  @Gen virtual Bool cold() { has(\"cold\") }",
      "",
      "  ** Not a marker",
      "  @Gen virtual Str dis() { get(\"dis\") }",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)

    // required marker getters are removed, optional ones retyped
    stale := [
      "@Gen",
      "const class TestMarker : WrapDict",
      "{",
      "  ** Required marker",
      "  @Gen virtual Marker hot() { get(\"hot\") }",
      "",
      "  ** Optional marker",
      "  @Gen virtual Bool cold() { has(\"cold\") }",
      "",
      "  ** Not a marker",
      "  @Gen virtual Str dis() { get(\"dis\") }",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, stale), expect)
  }

  ** Const field slots keep their implementation; only the
  ** return type and docs are regenerated
  Void testField()
  {
    xeto := [
      "// Field config for testing",
      "TestField: Dict {",
      "  // Display name",
      "  dis: Str",
      "",
      "  // Optional icon",
      "  icon: Str?",
      "",
      "  // Count of things",
      "  count: Number",
      "}",
      ].join("\n")
    src := [
      "@Gen",
      "const class TestField : WrapDict",
      "{",
      "  ** stale doc",
      "  @Gen const Str dis",
      "",
      "  @Gen const Ref icon",
      "",
      "  @Gen const Str count := 7",
      "}",
      ].join("\n")
    expect := [
      "**",
      "** Field config for testing",
      "**",
      "@Gen",
      "const class TestField : WrapDict",
      "{",
      "  ** Display name",
      "  @Gen const Str dis",
      "",
      "  ** Optional icon",
      "  @Gen const Str? icon",
      "",
      "  ** Count of things",
      "  @Gen const Number count := 7",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)
  }

  ** Field retype must match the slot name as a whole identifier,
  ** not inside an earlier token such as 'ti' in 'Duration'
  Void testFieldName()
  {
    xeto := [
      "TestFieldName: Dict {",
      "  ti: Duration",
      "  r: Number",
      "}",
      ].join("\n")
    src := [
      "@Gen",
      "const class TestFieldName : WrapDict",
      "{",
      "  @Gen const Duration ti",
      "",
      "  @Gen const Number r",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), src)
  }

  ** A Settings class maps to its ext spec by name and the spec
  ** owns each whole field: facet, type, and default
  Void testSettings()
  {
    xeto := [
      "// Ext doc is not the settings doc",
      "TestExt: Ext {",
      "  // Thread count",
      "  threads: Int <restart, minVal:1, maxVal:9> 50",
      "",
      "  // Linger time",
      "  linger: Duration 10min",
      "",
      "  // Optional name",
      "  name: Str? <placeholder:\"none\">",
      "",
      "  // Default title",
      "  title: Str \"hi\"",
      "",
      "  // Optional flag",
      "  debug: Marker?",
      "",
      "  // Hidden",
      "  secret: Uri? <nodoc> \"http://foo/\"",
      "",
      "  // Mode",
      "  mode: TestMode \"b\"",
      "",
      "  // Size",
      "  size: Number <unit:\"MB\"> 10MB",
      "",
      "  // Schemes",
      "  schemes: List<of:Str, val: List {\"http\", \"https\"}>",
      "",
      "  // Tags",
      "  tags: List<of:Str>",
      "",
      "  // Target",
      "  target: Ref? <of:Spec, readonly, multiLine>",
      "}",
      "",
      "TestMode: Enum { a, b }",
      ].join("\n")
    src := [
      "** Settings for test",
      "@Gen",
      "const class TestSettings : Settings",
      "{",
      "  new make(Dict d, |This| f) : super(d) { f(this) }",
      "",
      "  ** stale",
      "  @Gen @Setting const Int threads := 3",
      "",
      "  @Gen @Setting const Str gone",
      "}",
      ].join("\n")
    expect := [
      "** Settings for test",
      "@Gen",
      "const class TestSettings : Settings",
      "{",
      "  new make(Dict d, |This| f) : super(d) { f(this) }",
      "",
      "  ** Thread count",
      "  @Gen @Setting { meta = \"restart\\nminVal: 1\\nmaxVal: 9\" }",
      "  const Int threads := 50",
      "",
      "  ** Linger time",
      "  @Gen @Setting",
      "  const Duration linger := 10min",
      "",
      "  ** Optional name",
      "  @Gen @Setting { meta = \"placeholder: \\\"none\\\"\" }",
      "  const Str? name",
      "",
      "  ** Default title",
      "  @Gen @Setting",
      "  const Str title := \"hi\"",
      "",
      "  ** Optional flag",
      "  @Gen @Setting",
      "  const Bool debug := false",
      "",
      "  ** Hidden",
      "  @NoDoc @Gen @Setting",
      "  const Uri? secret := `http://foo/`",
      "",
      "  ** Mode",
      "  @Gen @Setting { meta = \"enum: \\\"a, b\\\"\" }",
      "  const Str mode := \"b\"",
      "",
      "  ** Size",
      "  @Gen @Setting { meta = \"unit: MB\" }",
      "  const Number size := Number(10, Unit(\"MB\"))",
      "",
      "  ** Schemes",
      "  @Gen @Setting",
      "  const Str[] schemes := [\"http\", \"https\"]",
      "",
      "  ** Tags",
      "  @Gen @Setting",
      "  const Str[] tags := Str[,]",
      "",
      "  ** Target",
      "  @Gen @Setting { meta = \"multiLine\\nro\\nof: @sys::Spec\" }",
      "  const Ref? target",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)
  }

  ** A Settings class maps to a mixin of an ext of another lib and
  ** has only the mixin's own slots
  Void testSettingsMixin()
  {
    xeto := [
      "pragma: Lib < version: \"0.0.0\", depends: { { lib:\"sys\" }, { lib:\"hx\" }, { lib:\"hx.user\" } } >",
      "+UserExt {",
      "  // Max resets",
      "  maxResets: Int 3",
      "}",
      ].join("\n")
    src := [
      "@Gen",
      "const class UserSettings : Settings",
      "{",
      "  @Gen @Setting const Int maxResets := 5",
      "}",
      ].join("\n")
    expect := [
      "@Gen",
      "const class UserSettings : Settings",
      "{",
      "  ** Max resets",
      "  @Gen @Setting",
      "  const Int maxResets := 3",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)
  }

  ** Field retype keeps facet and initializer lines of a
  ** declaration spanning multiple lines
  Void testFieldMultiLine()
  {
    xeto := [
      "TestFieldMulti: Dict {",
      "  dis: Str",
      "  tags: List<of:Str>",
      "}",
      ].join("\n")
    src := [
      "@Gen",
      "const class TestFieldMulti : WrapDict",
      "{",
      "  @Gen",
      "  const Str dis",
      "",
      "  @Gen const Ref[] tags := [",
      "    \"a\",",
      "  ]",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), src.replace("Ref[]", "Str[]"))
  }

  ** Slot types declared by @Gen types in the scanned source
  ** resolve to those Fantom types even before their pod is built
  Void testScannedSlotTypes()
  {
    xeto := [
      "TestMode: Enum { auto, manual }",
      "TestPart: Dict {}",
      "TestHolder: Dict {",
      "  mode: TestMode",
      "  part: TestPart?",
      "  modes: List<of:TestMode>",
      "}",
      ].join("\n")
    src := [
      "@Gen",
      "enum class TestMode",
      "{",
      "  auto,",
      "",
      "  manual",
      "}",
      "",
      "@Gen",
      "const mixin TestPart",
      "{",
      "}",
      "",
      "@Gen",
      "const mixin TestHolder",
      "{",
      "}",
      ].join("\n")
    expect := src.replace("const mixin TestHolder\n{\n}", [
      "const mixin TestHolder",
      "{",
      "  @Gen abstract TestMode mode()",
      "",
      "  @Gen abstract TestPart? part()",
      "",
      "  @Gen abstract TestMode[] modes()",
      "}",
      ].join("\n"))
    verifyEq(genTemp(xeto, src), expect)
  }

  ** Funcs mode aligns @Api methods: docs synced, params verified
  Void testFuncs()
  {
    xeto := [
      "+Funcs {",
      "  // Add two numbers together",
      "  add: Func { a: Number, b: Number, returns: Number }",
      "",
      "  // Say hello to somebody",
      "  hello: Func <admin> { name: Str?, returns: Str }",
      "}",
      ].join("\n")
    src := [
      "@Gen",
      "const class TempFuncs",
      "{",
      "  ** stale doc",
      "  @Api @Axon",
      "  static Number add(Number a, Number b)",
      "  {",
      "    a + b",
      "  }",
      "",
      "  @Api @Axon { admin = true }",
      "  static Str hello(Str? name := null)",
      "  {",
      "    \"hello \" + (name ?: \"world\")",
      "  }",
      "}",
      ].join("\n")
    expect := [
      "@Gen",
      "const class TempFuncs",
      "{",
      "  ** Add two numbers together",
      "  @Api @Axon",
      "  static Number add(Number a, Number b)",
      "  {",
      "    a + b",
      "  }",
      "",
      "  ** Say hello to somebody",
      "  @Api @Axon { admin = true }",
      "  static Str hello(Str? name := null)",
      "  {",
      "    \"hello \" + (name ?: \"world\")",
      "  }",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)
  }

  ** Funcs mode with omitDocs strips Fantom docs
  Void testFuncsOmitDocs()
  {
    xeto := [
      "+Funcs {",
      "  // Add two numbers together",
      "  add: Func { a: Number, b: Number, returns: Number }",
      "}",
      ].join("\n")
    src := [
      "@Gen { meta = Str<|omitDocs|> }",
      "const class TempFuncs",
      "{",
      "  ** stale doc",
      "  @Api @Axon",
      "  static Number add(Number a, Number b) { a + b }",
      "}",
      ].join("\n")
    expect := [
      "@Gen { meta = Str<|omitDocs|> }",
      "const class TempFuncs",
      "{",
      "  @Api @Axon",
      "  static Number add(Number a, Number b) { a + b }",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)
  }

  ** New spec funcs are stubbed out with doc, facets, sig, and body
  Void testFuncsStub()
  {
    xeto := [
      "+Funcs {",
      "  // Add two numbers together",
      "  add: Func { a: Number, b: Number, returns: Number }",
      "",
      "  // Say hello to somebody",
      "  hello: Func <admin> { name: Str?, checked: Bool, returns: Str }",
      "",
      "  // Do something destructive",
      "  nuke: Func <nodoc, su> { target: Ref, returns: None }",
      "}",
      ].join("\n")
    src := [
      "@Gen",
      "const class TempFuncs",
      "{",
      "  ** Add two numbers together",
      "  @Api @Axon",
      "  static Number add(Number a, Number b) { a + b }",
      "}",
      ].join("\n")
    expect := [
      "@Gen",
      "const class TempFuncs",
      "{",
      "  ** Add two numbers together",
      "  @Api @Axon",
      "  static Number add(Number a, Number b) { a + b }",
      "",
      "  ** Say hello to somebody",
      "  @Api @Axon { admin = true }",
      "  static Str hello(Str? name := null, Bool checked := true)",
      "  {",
      "    throw Err(\"TODO\")",
      "  }",
      "",
      "  ** Do something destructive",
      "  @NoDoc @Api @Axon { su = true }",
      "  static Void nuke(Ref target)",
      "  {",
      "    throw Err(\"TODO\")",
      "  }",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)
  }

  ** Funcs mode errors on param count mismatch and extra funcs
  Void testFuncsErrs()
  {
    xeto := [
      "+Funcs {",
      "  add: Func { a: Number, b: Number, returns: Number }",
      "}",
      ].join("\n")

    // param count mismatch and extra mult
    src := [
      "@Gen",
      "const class TempFuncs",
      "{",
      "  @Api @Axon",
      "  static Number add(Number a) { a }",
      "",
      "  @Api @Axon",
      "  static Number mult(Number a, Number b) { a * b }",
      "}",
      ].join("\n")
    verifyErr(XetoCompilerErr#) { genTemp(xeto, src) }
  }

  ** Enum items regenerate from spec preserving ctor args by name
  Void testEnumItems()
  {
    src := [
      "**",
      "** Tests available to the StrTest component.",
      "**",
      "@Gen",
      "enum class StrTestType",
      "{",
      "  eq(\"=\"),",
      "",
      "  bogus,",
      "",
      "  contains(null)",
      "",
      "  private new make(Str? op) { this.op = op }",
      "",
      "  const Str? op",
      "}",
      ]
    expect := [
      "**",
      "** Tests available to the StrTest component.",
      "**",
      "@Gen",
      "enum class StrTestType",
      "{",
      "  eq(\"=\"),",
      "",
      "  eqIgnoreCase,",
      "",
      "  startsWith,",
      "",
      "  endsWith,",
      "",
      "  contains(null)",
      "",
      "  private new make(Str? op) { this.op = op }",
      "",
      "  const Str? op",
      "}",
      ]
    verifyGen(src, expect)
  }

  ** An item is its spec name; one whose key differs is passed its key
  Void testKeyedEnumItems()
  {
    xeto := [
      "TestSize: Enum {",
      "  def <key:\"default\">",
      "  sm",
      "  iconXs <key:\"icon-xs\">",
      "}",
      ].join("\n")
    src := [
      "@Gen",
      "enum class TestSize : KeyedEnum",
      "{",
      "  def,",
      "",
      "  iconXs(\"old\")",
      "",
      "  private new make(Str? key := null) { this.key = key ?: name }",
      "",
      "  override const Str key",
      "}",
      ].join("\n")
    expect := [
      "@Gen",
      "enum class TestSize : KeyedEnum",
      "{",
      "  def(\"default\"),",
      "",
      "  sm,",
      "",
      "  iconXs(\"icon-xs\")",
      "",
      "  private new make(Str? key := null) { this.key = key ?: name }",
      "",
      "  override const Str key",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)

    // keys need the mixin
    verifyErr(XetoCompilerErr#) { genTemp(xeto, src.replace(" : KeyedEnum", "")) }
  }

  ** New slots insert after the constructors which lead the body; a
  ** banner set apart by a blank line is not the type's doc; inserted
  ** lines are followed by a blank one when a member comes next
  Void testSkeleton()
  {
    xeto := [
      "// Test widget",
      "TestWidget: sys.comp::Comp {",
      "  a: Str  // Slot a",
      "}",
      "// Test mode",
      "TestMode: Enum { auto, manual }",
      ].join("\n")
    src := [
      "@Gen",
      "class TestWidget",
      "{",
      "  new make() {}",
      "",
      "  Void foo() {}",
      "}",
      "",
      "**************************************************************************",
      "** TestMode",
      "**************************************************************************",
      "",
      "@Gen",
      "enum class TestMode",
      "{",
      "  static TestMode defVal() { auto }",
      "}",
      ].join("\n")
    expect := [
      "**",
      "** Test widget",
      "**",
      "@Gen",
      "class TestWidget",
      "{",
      "  new make() {}",
      "",
      "  ** Slot a",
      "  @Gen virtual Str a { get {get(\"a\")} set {setUnchecked(\"a\", it)} }",
      "",
      "  Void foo() {}",
      "}",
      "",
      "**************************************************************************",
      "** TestMode",
      "**************************************************************************",
      "",
      "**",
      "** Test mode",
      "**",
      "@Gen",
      "enum class TestMode",
      "{",
      "  auto,",
      "",
      "  manual",
      "",
      "  static TestMode defVal() { auto }",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)
  }

  ** An interface has the comp shape: fields backed by get/set,
  ** and a stub for each func slot
  Void testInterface()
  {
    xeto := [
      "TestBase: Interface <abstract>",
      "// Test widget",
      "TestWidget: TestBase {",
      "  a: Str      // Slot a",
      "  b: Int?     // Slot b",
      "  c: Func { returns: Str }",
      "}",
      ].join("\n")
    src := [
      "@Gen",
      "class TestWidget",
      "{",
      "}",
      ].join("\n")
    expect := [
      "**",
      "** Test widget",
      "**",
      "@Gen",
      "class TestWidget",
      "{",
      "  ** Slot a",
      "  @Gen virtual Str a { get {get(\"a\")} set {setUnchecked(\"a\", it)} }",
      "",
      "  ** Slot b",
      "  @Gen virtual Int? b { get {get(\"b\")} set {setUnchecked(\"b\", it)} }",
      "",
      "  @Gen Str c() { call(\"c\") }",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)
  }

  ** Scalars sync their type doc only; members are hand-written
  Void testScalarDoc()
  {
    xeto := [
      "// Logical icon name resolved against the installed manifest",
      "Icon: Scalar \"blank\"",
      ].join("\n")
    src := [
      "**",
      "** Stale doc to be replaced",
      "**",
      "@Gen",
      "const mixin Icon",
      "{",
      "  ** Icon name key",
      "  abstract Str name()",
      "}",
      ].join("\n")
    expect := [
      "**",
      "** Logical icon name resolved against the installed manifest",
      "**",
      "@Gen",
      "const mixin Icon",
      "{",
      "  ** Icon name key",
      "  abstract Str name()",
      "}",
      ].join("\n")
    verifyEq(genTemp(xeto, src), expect)
    verifyEq(genTemp(xeto, expect), expect)
  }

  ** Slots in the @Gen meta skip list are not generated
  Void testSkip()
  {
    src := [
      "**",
      "** The output of this component generates a sine wave.",
      "**",
      "@Gen { meta = Str<|skip:\"period,freq\"|> }",
      "class SineWave : HxComp",
      "{",
      "  ** The computed sine wave",
      "  @Gen virtual StatusNumber out() { get(\"out\") }",
      "",
      "  ** The height of the sine wave from its lowest to highest point",
      "  @Gen virtual Float amplitude { get {get(\"amplitude\")} set {setUnchecked(\"amplitude\", it)} }",
      "",
      "  ** The distance from zero that the sine wave's amplitude is shifted",
      "  @Gen virtual Float offset { get {get(\"offset\")} set {setUnchecked(\"offset\", it)} }",
      "}",
      ]
    verifyGen(src, src)
  }

  ** Funcs of an interface are stubbed as a call by name; a callback,
  ** an event and an inherited func have no stub
  Void testMethodStubs()
  {
    xeto := [
      "TestBase: Interface {",
      "  // Selected ids",
      "  selected: Func { returns: List? <of:Str> }",
      "",
      "  // Pick an item",
      "  pick: Func <nodoc> { id: Str, count: Int?, returns: Str }",
      "",
      "  // Reset the state",
      "  reset: Func { returns: None }",
      "",
      "  // Reserved name",
      "  new: Func",
      "",
      "  // Callback",
      "  onLoad: Func { id: Str }",
      "",
      "  // Event",
      "  picked: Func { event: Dict, detail: Str }",
      "}",
      "",
      "TestSub: TestBase {",
      "  selected: Func <axon:\"[]\">",
      "",
      "  // Clear the items",
      "  clear: Func",
      "}",
      ].join("\n")
    src := [
      "@Gen class TestBase",
      "{",
      "  ** stale",
      "  @Gen Obj? selected() { call(\"wrong\") }",
      "",
      "  ** not a method any more",
      "  @Gen Obj? gone() { call(\"gone\") }",
      "",
      "  protected virtual Obj? onLoad(Str id) { null }",
      "}",
      "",
      "@Gen class TestSub : TestBase",
      "{",
      "}",
      ]
    expect := [
      "@Gen class TestBase",
      "{",
      "  ** Selected ids",
      "  @Gen Str[]? selected() { call(\"selected\") }",
      "",
      "  ** Pick an item",
      "  @NoDoc @Gen Str pick(Str id, Int? count) { call(\"pick\", [\"id\":id, \"count\":count]) }",
      "",
      "  ** Reset the state",
      "  @Gen Void reset() { call(\"reset\") }",
      "",
      "  ** Reserved name",
      "  @Gen Obj? _new() { call(\"new\") }",
      "",
      "  protected virtual Obj? onLoad(Str id) { null }",
      "}",
      "",
      "@Gen class TestSub : TestBase",
      "{",
      "  ** Clear the items",
      "  @Gen Obj? clear() { call(\"clear\") }",
      "}",
      ]
    verifyEq(genTemp(xeto, src.join("\n")), expect.join("\n"))
  }

  ** Generated output run thru the pipeline again is unchanged
  Void testIdempotent()
  {
    src := [
      "using xeto",
      "",
      "@Gen",
      "abstract class Logic : HxComp",
      "{",
      "  @Gen virtual Str? out() { get(\"out\") }",
      "}",
      ]
    first := gen(src.join("\n"))
    verifyEq(gen(first), first)
  }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  ** Run scan/gen/merge pipeline on source; return generated source
  private Str gen(Str src)
  {
    c := GenCompiler { it.logger = XetoLog.makeOutStream(Buf().out) }
    return genWith(c, c.ns.lib("hx.comps"), src)
  }

  ** Run pipeline against a temp lib compiled from xeto source
  ** Compile temp lib and gen; the "TempFuncs" placeholder class
  ** name is mapped to the actual temp lib funcs class name
  private Str genTemp(Str xetoSrc, Str src)
  {
    c := GenCompiler { it.logger = XetoLog.makeOutStream(Buf().out) }
    lib := c.ns.compileTempLib(xetoSrc)
    name := XetoUtil.fantomFuncTypeNames(lib).first
    out := genWith(c, lib, src.replace("TempFuncs", name))
    return out.replace(name, "TempFuncs")
  }

  private Str genWith(GenCompiler c, Lib lib, Str src)
  {
    pod := APod([lib], "test", File(`test/`))
    f := FileScanner(c, pod, File(`test/Test.fan`), src).scan
    pod.files.add(f)
    c.ast = Ast([pod])
    c.run([GenEdits()])
    return f.genLines.join("\n")
  }

  private Void verifyGen(Str[] src, Str[] expect)
  {
    actual := gen(src.join("\n"))
    verifyEq(actual, expect.join("\n"))
  }
}


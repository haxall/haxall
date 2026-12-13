//
// Copyright (c) 2009, SkyFoundry LLC
// Licensed under the Academic Free License version 3.0
//
// History:
//   04 Sep 2009  Brian Frank  Creation
//

using concurrent
using util
using xeto
using haystack

**
** Stream based parser for Axon scripts.
**
@Js @NoDoc
class Parser
{

//////////////////////////////////////////////////////////////////////////
// Constructor
//////////////////////////////////////////////////////////////////////////

  new make(InStream in, FileLoc startLoc := FileLoc.unknown)
    : this.makeTokenizer(Tokenizer(in, startLoc))
  {
  }

  ** Construct with a subclass tokenizer, such as one for a language
  ** which embeds Axon and produces `Token.foreign` for its own tokens
  protected new makeTokenizer(Tokenizer tokenizer)
  {
    this.tokenizer = tokenizer
    cur = peek = peekPeek = Token.eof
    consume
    consume
    consume
  }

//////////////////////////////////////////////////////////////////////////
// Parse expression
//////////////////////////////////////////////////////////////////////////

  ** Parse any expression
  Expr parse()
  {
    awaits = Expr[,]
    r := cur === Token.defcompKeyword ? defcomp("top", Etc.dict0) : expr
    verifyEof
    checkAwaits(r)
    return r
  }

  ** New style top where params come from Xeto
  TopFn parseTopBody(Str name, FnParam[] params, Dict meta)
  {
    curName = name
    fn := lambdaBody(curLoc, params, meta)
    verifyEof
    return fn
  }

  ** Old style top that includes params and can be defcomp
  TopFn parseTopWithParams(Str name, Dict meta := Etc.dict0)
  {
    loc := curLoc
    curName = name
    Fn? fn := null

    if (cur === Token.defcompKeyword)
    {
      fn = defcomp(name, meta)
    }
    else
    {
      if (cur !== Token.lparen) throw err("Expecting '(...) =>' top-level function")
      consume(Token.lparen)
      params := params()
      if (cur !== Token.fnEq) throw err("Expecting '(...) =>' top-level function")
      consume(Token.fnEq)
      fn = lambdaBody(loc, params, meta)
    }

    verifyEof
    return fn
  }

  ** Parse a list of expressions separated by "|" pipe.
  Expr[] parsePipeline()
  {
    acc := Expr[,]
    acc.add(expr)
    while (cur === Token.pipe)
    {
      consume
      acc.add(expr)
    }
    verifyEof
    return acc
  }

  ** Parse either type name, type qname, or default expression
  protected Expr axonParam()
  {
    inAxonParam = true
    res := expr
    inAxonParam = false
    return res
  }

  protected Expr namedExpr(Str name)
  {
    curName = name
    e := expr
    curName = null
    return e
  }

  protected Expr expr()
  {
    if (cur === Token.id)
    {
      if (peek === Token.colon) return def
      if (peek === Token.fnEq) return lambda1
    }
    if (cur === Token.doKeyword)     return doBlock
    if (cur === Token.ifKeyword)     return ifExpr
    if (cur === Token.returnKeyword) return returnExpr
    if (cur === Token.throwKeyword)  return throwExpr
    if (cur === Token.tryKeyword)    return tryCatchExpr
    if (cur === Token.switchKeyword) return switchExpr
    return assignExpr
  }

  private Expr doBlock()
  {
    consume(Token.doKeyword)
    exprs := [expr]
    while (true)
    {
      if (cur === Token.endKeyword) { consume; break }
      if (cur === Token.elseKeyword) break  // can omit end for else
      if (cur === Token.catchKeyword) break // can omit end for catch
      if (cur === Token.eof) throw err("Expecting 'end', not end of file")
      eos
      if (cur === Token.endKeyword) { consume; break }
      if (cur === Token.elseKeyword) break  // can omit end for else
      if (cur === Token.catchKeyword) break // can omit end for catch
      if (cur === Token.eof) throw err("Expecting 'end', not end of file")
      exprs.add(expr)
    }
    return Block(exprs)
  }

  protected Bool isEos()
  {
    cur === Token.semicolon || nl
  }

  protected Void eos()
  {
    if (cur === Token.semicolon) { consume; return }
    if (nl) return
    if (cur === Token.question) throw ternaryErr
    throw err("Expecting newline or semicolon, not $curToStr")
  }

//////////////////////////////////////////////////////////////////////////
// CompDef
//////////////////////////////////////////////////////////////////////////

  private Fn defcomp(Str name, Dict meta)
  {
    // removed in 4.0.5
    throw err("defcomp is not longer supported")
  }

//////////////////////////////////////////////////////////////////////////
// Def
//////////////////////////////////////////////////////////////////////////

  **
  ** Name definition:
  **
  **     <def> :=  <id> ":" <expr>
  **
  private DefineVar def()
  {
    loc := curLoc
    name := consumeId("variable name")
    consume(Token.colon)
    return DefineVar(loc, name, namedExpr(name))
  }

//////////////////////////////////////////////////////////////////////////
// If Expression
//////////////////////////////////////////////////////////////////////////

  **
  ** If/then/else:
  **
  **     <if>  :=  "if" "(" <expr> ")" <expr> ["else" <expr>]
  **
  private Obj ifExpr()
  {
    loc := curLoc
    consume
    consume(Token.lparen)
    cond := expr
    consume(Token.rparen)
    trueVal  := expr
    Expr falseVal := Literal.nullVal
    if (cur === Token.elseKeyword)
    {
      consume
      falseVal = expr
    }
    return If(cond, trueVal, falseVal)
  }

//////////////////////////////////////////////////////////////////////////
// Return Expression
//////////////////////////////////////////////////////////////////////////

  **
  ** Throw
  **
  **     <throw>  :=  "throw" <expr>
  **
  private Obj returnExpr()
  {
    consume(Token.returnKeyword)
    if (nl) throw err("return must be followed by expr on same line")
    return Return(expr)
  }

//////////////////////////////////////////////////////////////////////////
// Throw Expression
//////////////////////////////////////////////////////////////////////////

  **
  ** Return:
  **
  **     <return>  :=  "return" <expr>
  **
  private Obj throwExpr()
  {
    consume(Token.throwKeyword)
    if (nl) throw err("throw must be followed by expr on same line")
    return Throw(expr)
  }

//////////////////////////////////////////////////////////////////////////
// Try/Catch Expression
//////////////////////////////////////////////////////////////////////////

  **
  ** Try/catch:
  **
  **     <tryCatch>  :=  "try" <expr> "catch" ["(" <id> ")"] <expr>
  **
  private Obj tryCatchExpr()
  {
    consume(Token.tryKeyword)
    body := expr
    consume(Token.catchKeyword)
    Str? errVarName := null
    if (cur === Token.lparen && peek == Token.id && peekPeek === Token.rparen)
    {
      consume
      errVarName = consumeId("exception variable name")
      consume
    }
    catcher := expr
    return TryCatch(body, errVarName, catcher)
  }

//////////////////////////////////////////////////////////////////////////
// Switch Expression
//////////////////////////////////////////////////////////////////////////

  **
  ** Switch with pattern matching cases:
  **
  **     <switch>   :=  "switch" "(" <expr> ")" <case>* [<default>] "end"
  **     <case>     :=  "case" <pattern> [<guard>] "=>" <expr>
  **     <guard>    :=  "if" "(" <expr> ")"
  **     <default>  :=  "default" "=>" <expr>
  **
  private Expr switchExpr()
  {
    loc := curLoc
    consume(Token.switchKeyword)
    consume(Token.lparen)
    subject := expr
    consume(Token.rparen)

    cases := SwitchCase[,]
    Expr? defExpr := null
    while (true)
    {
      if (cur === Token.semicolon) { consume; continue }
      if (cur === Token.endKeyword) { consume; break }
      if (defExpr != null) throw err("Expecting 'end' after default case, not $curToStr")
      if (cur === Token.caseKeyword) { cases.add(switchCase); continue }
      if (cur === Token.defaultKeyword) { consume; consume(Token.fnEq); defExpr = expr; continue }
      throw err("Expecting 'case', 'default', or 'end', not $curToStr")
    }
    return SwitchExpr(loc, subject, cases, defExpr)
  }

  private SwitchCase switchCase()
  {
    consume(Token.caseKeyword)
    arm := caseArm
    consume(Token.fnEq)
    return SwitchCase(arm.loc, arm.pattern, arm.guard, expr)
  }

  ** Parse case pattern and optional guard with a null body.  Hosts
  ** such as sketch use it to parse arms which draw their own body.
  protected SwitchCase caseArm()
  {
    loc := curLoc
    p := casePattern
    Expr? guard := null
    if (cur === Token.ifKeyword)
    {
      consume
      consume(Token.lparen)
      guard = expr
      consume(Token.rparen)
    }
    return SwitchCase(loc, p, guard, Literal.nullVal)
  }

  **
  ** Pattern:
  **
  **     <pattern>     :=  <orPattern> ["as" <id>]
  **     <orPattern>   :=  <primary> ("or" <primary>)*
  **     <primary>     :=  <dictPattern> | <enumItem> | <specName> [<dictPattern>] | <rangeOrLit>
  **     <dictPattern> :=  "{" [<slotPattern> ("," <slotPattern>)* [","]] "}"
  **     <slotPattern> :=  (<idOrKeyword> | <str>) [":" <slotValue> ["?"]] ["as" <id>]
  **     <slotValue>   :=  <orPattern>  // without dict patterns
  **     <enumItem>    :=  <enumName> "." <idOrKeyword>
  **     <enumName>    :=  <specName>  // spec must be an Enum
  **     <specName>    :=  [<qnameLib> "::"] <typename>
  **     <rangeOrLit>  :=  <literal> [".." <literal>]
  **
  private Pattern casePattern()
  {
    bindNames = Str[,]
    try
      return pattern
    finally
      bindNames = null
  }

  private Pattern pattern()
  {
    p := orPattern(false)
    if (!isContextual("as")) return p
    consume
    return BindPattern(p, bind)
  }

  ** Alternatives cannot bind names
  private Pattern orPattern(Bool inSlot)
  {
    numBinds := bindNames.size
    alts := [primary(inSlot)]
    while (cur === Token.orKeyword) { consume; alts.add(primary(inSlot)) }
    if (alts.size == 1) return alts.first
    if (bindNames.size != numBinds) throw err("Pattern alternatives cannot bind names")
    return OrPattern(alts)
  }

  ** Consume binding name and check it is unique within the pattern
  private Str bind()
  {
    name := consumeId("pattern binding name")
    if (bindNames.contains(name)) throw err("Duplicate pattern binding: $name")
    bindNames.add(name)
    return name
  }

  protected Bool isContextual(Str keyword) { cur === Token.id && curVal == keyword }

  private Pattern primary(Bool inSlot)
  {
    if (cur === Token.lbrace) return dictPattern(null, inSlot)
    if (cur === Token.typename || (cur === Token.id && (peek === Token.doubleColon || peek === Token.dot)))
    {
      spec := specName
      if (cur === Token.dot) { consume; return EnumPattern(spec, consumeIdOrKeyword("enum item name")) }
      if (cur === Token.lbrace && !nl) return dictPattern(SpecPattern(spec), inSlot)
      return SpecPattern(spec)
    }
    return rangeOrLit
  }

  private DictPattern dictPattern(SpecPattern? spec, Bool inSlot)
  {
    loc := spec?.loc ?: curLoc
    if (inSlot) throw err("Nested dict patterns not supported")
    consume(Token.lbrace)
    slots := SlotPattern[,]
    while (cur !== Token.rbrace)
    {
      slotLoc := curLoc
      name := cur === Token.val && curVal is Str ? consumeVal : consumeIdOrKeyword("slot name")
      Pattern? p := null
      optional := false
      Str? bindName := null
      if (cur === Token.colon)
      {
        consume
        p = orPattern(true)
        if (cur === Token.question) { consume; optional = true }
      }
      if (isContextual("as")) { consume; bindName = bind }
      slots.add(SlotPattern(slotLoc, name, p, optional, bindName))
      if (cur !== Token.comma) break
      consume
    }
    consume(Token.rbrace)
    return DictPattern(loc, spec, slots)
  }

  private TopName specName()
  {
    if (cur === Token.typename) return termTypename
    loc := curLoc
    lib := StrBuf().add(consumeId("lib name"))
    while (cur === Token.dot) { consume; lib.addChar('.').add(consumeId("lib name")) }
    consume(Token.doubleColon)
    name := curVal
    consume(Token.typename)
    return TopName(loc, lib.toStr, name)
  }

  private Pattern rangeOrLit()
  {
    loc := curLoc
    start := literalVal
    if (cur !== Token.dotDot) return LiteralPattern(loc, start)
    consume
    end := literalVal
    if (start == null || start.typeof !== end?.typeof) throw err("Range bounds must be same type", loc)
    return RangePattern(loc, start, end)
  }

  private Obj? literalVal()
  {
    loc := curLoc
    lit := unaryExpr.foldConst
    if (!lit.isConst) throw err("Expecting pattern, not expr", loc)
    return lit.constVal
  }

//////////////////////////////////////////////////////////////////////////
// Collections
//////////////////////////////////////////////////////////////////////////

  **
  ** List
  **
  **     <list>      := "[" <listItems> "]"
  **     <listItems> := [ <expr> ("," <expr>)* [","] ]
  **
  private Expr list()
  {
    consume(Token.lbracket)
    if (cur === Token.rbracket) { consume; return ListExpr.empty }
    acc := Expr[,]
    allValsConst := true
    while (true)
    {
      val := expr
      if (val.type === ExprType.def || cur === Token.colon) throw err("List cannot contain ':' pairs (use dict {key:val})", val.loc)
      acc.add(val)
      if (!val.isConst) allValsConst = false
      if (cur !== Token.comma) break
      consume
      if (cur === Token.rbracket) break
    }
    consume(Token.rbracket)
    return ListExpr(acc, allValsConst)
  }

  **
  ** Dict
  **
  **     <dict>          := "{" <dictItems> "}"
  **     <dictItems>     := [ <dictItem> ("," <dictItem>)* [","] ]
  **     <dictItem>      := <dictVal> | <dictMarker> | <dictRemove>
  **     <dictVal>       := <id> ":" <expr>
  **     <dictMarker>    := <id>
  **     <dictRemove>    := "-" <id>
  **
  private DictExpr dict()
  {
    open := Token.lbrace
    close := Token.rbrace

    consume(open)
    if (cur === close) { consume; return DictExpr.empty }
    loc := curLoc
    names := Str[,]
    vals  := Expr[,]
    allValsConst := true
    while (true)
    {
      Expr val := Literal.markerVal
      if (cur === Token.minus)
      {
        consume
        val = Literal.noneVal
      }

      Str? name
      if (cur === Token.val && curVal is Str) { name = curVal; consume }
      else name = consumeIdOrKeyword("dict tag name")

      names.add(name)
      if (cur === Token.colon)
      {
        if (val === Literal.noneVal) throw err("Cannot have both - and val in dict: $name")
        consume
        val = expr
      }
      if (!val.isConst) allValsConst = false
      vals.add(val)
      if (cur !== Token.comma)
      {
        if (cur !== close) throw err("Expecting colon and value after $name.toCode dict literal")
        break
      }
      consume
      if (cur === close) break
    }
    consume(close)

    return DictExpr(loc, names, vals, allValsConst)
  }

  ** Parse dict literal
  protected Dict constDict()
  {
    expr := dict
    if (expr.constVal == null) throw err("Dict cannot use expressions", expr.loc)
    return expr.constVal
  }

//////////////////////////////////////////////////////////////////////////
// Operator Expressions
//////////////////////////////////////////////////////////////////////////

  **
  ** Assignment expression:
  **
  **      <assignExpr> :=  <elvisExpr> ("=" <assignExpr>)
  **
  private Expr assignExpr()
  {
    // this is tree if built to the right (others to the left)
    expr := elvisExpr
    if (cur !== Token.assign) return expr
    if (expr.type === ExprType.dotCall && ((DotCall)expr).nullSafe) throw err("Null-safe call is not assignable", expr.loc)
    consume
    return Assign(expr, this.expr())
  }

  **
  ** Elvis expression:
  **
  **     <elvisExpr>  :=  <condOrExpr> ["?:" (<throw> | <condOrExpr>)]
  **
  private Expr elvisExpr()
  {
    expr := condOrExpr
    if (cur !== Token.elvis) return expr
    consume
    return Elvis(expr, cur === Token.throwKeyword ? throwExpr : condOrExpr)
  }

  **
  ** Conditional or expression:
  **
  **     <condOrExpr>   :=  <condAndExpr> ("or" <condAndExpr>)*
  **
  private Expr condOrExpr()
  {
    expr := condAndExpr
    if (cur !== Token.orKeyword) return expr
    consume
    return Or(expr, condOrExpr)
  }

  **
  ** Conditional and expression:
  **
  **     <condAndExpr>  :=  <compareExpr> ("and" <compareExpr>)*
  **
  private Expr condAndExpr()
  {
    expr := compareExpr
    if (cur !== Token.andKeyword) return expr
    consume
    return And(expr, condAndExpr)
  }

  **
  ** Comparison expression:
  **
  **     <compareExpr>  :=  <addExpr> (("==" | "!=" | "<" | "<=" | ">=" | ">") <addExpr>)*
  **
  private Expr compareExpr()
  {
    expr := rangeExpr
    switch (cur)
    {
      case Token.eq:    consume; return Eq(expr, rangeExpr)
      case Token.notEq: consume; return Ne(expr, rangeExpr)
      case Token.lt:    if (!inAxonParam) { consume; return Lt(expr, rangeExpr) }
      case Token.ltEq:  consume; return Le(expr, rangeExpr)
      case Token.gtEq:  consume; return Ge(expr, rangeExpr)
      case Token.gt:    if (!inAxonParam) { consume; return Gt(expr, rangeExpr) }
      case Token.cmp:   consume; return Cmp(expr, rangeExpr)
    }
    return expr
  }

  **
  ** Additive expression:
  **
  **     <rangeExpr>  :=  <addExpr> ".." <addExpr>
  **
  internal Expr rangeExpr()
  {
    expr := addExpr
    if (cur === Token.dotDot)
    {
      consume
      expr = RangeExpr(expr, addExpr)
    }
    return expr
  }

  **
  ** Additive expression:
  **
  **     <addExpr>  :=  <multExpr> (("+" | "-") <multExpr>)*
  **
  private Expr addExpr()
  {
    expr := multExpr
    while (true)
    {
      if (cur === Token.plus)  { consume; expr = Add(expr, multExpr); continue }
      if (cur === Token.minus) { consume; expr = Sub(expr, multExpr); continue }
      break
    }
    return expr
  }

  **
  ** Multiplicative expression:
  **
  **     <multExpr>  :=  <unaryExpr> (("*" | "/") <unaryExpr>)*
  **
  private Expr multExpr()
  {
    expr := unaryExpr
    while (true)
    {
      if (cur === Token.star)  { consume; expr = Mul(expr, unaryExpr); continue }
      if (cur === Token.slash) { consume; expr = Div(expr, unaryExpr); continue }
      break
    }
    return expr
  }

  **
  ** Unary expression:
  **
  **     <unaryExpr> :=  ("-" | "not") <termExpr> | <await>
  **
  private Expr unaryExpr()
  {
    if (cur === Token.awaitKeyword) return awaitExpr
    if (cur === Token.minus)      { consume; return Neg(termExpr).foldConst }
    if (cur === Token.notKeyword) { consume; return Not(termExpr).foldConst }
    return termExpr
  }

  **
  ** Await expression:
  **
  **     <await>  :=  "await" (<if> | <termExpr>)
  **
  private Expr awaitExpr()
  {
    if (awaits == null) throw awaitErr(curLoc)
    consume
    await := Await(cur === Token.ifKeyword ? ifExpr : termExpr)
    awaits.add(await)
    return await
  }

  ** Check each await is a top-level statement, the value of a
  ** top-level def or assign, or the body of a top-level try
  private Void checkAwaits(Expr root)
  {
    if (awaits.isEmpty) return
    stmts := root.type === ExprType.block ? ((Block)root).exprs : [root]
    stmts.each |stmt| { awaits.removeSame(awaitPos(stmt)) }
    if (!awaits.isEmpty) throw awaitErr(awaits.first.loc)
  }

  ** Expr of a top-level statement that may be an await
  private Expr awaitPos(Expr x)
  {
    if (x.type === ExprType.def) x = ((DefineVar)x).val
    else if (x.type === ExprType.assign) x = ((Assign)x).rhs
    if (x.type === ExprType.tryExpr) x = ((TryCatch)x).tryExpr
    return x
  }

  private SyntaxErr awaitErr(FileLoc loc) { err("Await not allowed here", loc) }

  **
  ** Term expression:
  **
  **     <termExpr>   :=  <termBase> <termChain>*
  **     <termChain>  :=  <call> | <dotCall> | <index> | <trapCall>
  **
  internal Expr termExpr(Expr? start := null)
  {
    expr := start ?: termBase
    if (inAxonParam && expr.type === ExprType.topName) return expr
    while (true)
    {
      if (cur === Token.lparen && !nl)   { expr = call(expr, false); continue }
      if (cur === Token.lbracket && !nl) { expr = index(expr); continue }
      if (cur === Token.dot)       { expr = call(expr, true); continue }
      if (cur === Token.safeDot)   { expr = call(expr, true, true); continue }
      if (cur === Token.arrow)     { expr = dictGet(expr); continue }
      if (cur === Token.safeArrow) { expr = dictGet(expr, true); continue }
      break
    }
    return expr
  }

  **
  ** Term base expression:
  **
  **     <termBase> :=  <var> | <groupedExpr> | <literal>
  **
  private Expr termBase()
  {
    if (cur === Token.lparen)   return parenExpr
    if (cur === Token.lbracket) return list
    if (cur === Token.lbrace)   return dict
    if (cur === Token.val)      return Literal(consumeVal)
    if (cur === Token.id)       return termId
    if (cur === Token.typename) return termTypename
    if (cur === Token.trueKeyword)  { consume; return Literal.trueVal }
    if (cur === Token.falseKeyword) { consume; return Literal.falseVal }
    if (cur === Token.nullKeyword)  { consume; return Literal.nullVal }
    throw err("Unexpected token $cur")
  }

  **
  ** When <termBase> is id, could be <var> or <qname>
  **
  private Expr termId()
  {
    loc := curLoc
    name := consumeId("name")
    var := Var(loc, name)

    if (cur === Token.doubleColon) return qname(var, null)

    return var
  }

  **
  ** When <termBase> is <typename>
  **
  private Expr termTypename()
  {
    loc := curLoc
    name := curVal
    consume(Token.typename)
    return TopName(loc, null, name)
  }

  **
  ** Convert dotted calls followed by "::" back into a qualified TopName.
  ** This method is called when we encounter a "::" after a string of dotted
  ** calls such as "a.b.c::foo".  We have to unroll the series of DotCall
  ** with a root Var into a library qname. This method is called when cur
  ** is doubleColon.
  **
  ** <qname>     :=  [<qnameLib> "::"] <qnameName>
  ** <qnameLib>  :=  <id> ("." <id>)*
  ** <qnameName> :=  <idOrKeyword> | <typename>
  **
  private Expr qname(Expr base, Str? lastLibName)
  {
    // consume :: name
    consume(Token.doubleColon)
    Str? name
    if (cur === Token.typename)
    {
      name = curVal
      consume
    }
    else
    {
      name = consumeIdOrKeyword("qname")
    }

    // build up list of names from end back to start
    libNames := Str[,]
    libNames.addNotNull(lastLibName)
    while (base.type !== ExprType.var)
    {
      if (base.type === ExprType.dotCall)
      {
        // dotted call such as "foo.bar.baz"
        dot := (DotCall)base
        if (dot.bareName)
        {
          libNames.add(dot.funcName)
          base = dot.args[0]
          continue
        }
      }
      throw err("Invalid qname lib name: $base", base.loc)
    }

    // var will be the first name in the lib path
    var := (Var)base
    libNames.add(var.name)
    libName := libNames.reverse.join(".")
    return TopName(base.loc, libName, name)
  }

  **
  ** Function application:
  **
  **     <call>         :=  "(" [<callArg> ("," <callArg>)*] [<lambda>]
  **     <callArg>      :=  <expr> | "_"
  **     <dotCall>      :=  ("." | "?.") [<nl>] <qname> [<call> | <lambda-1>]
  **
  private Expr call(Expr target, Bool isMethod, Bool nullSafe := false)
  {
    args := isMethod ? Expr?[target] : Expr?[,]

    methodName := "?"
    if (isMethod)
    {
      consume

      methodName = consumeIdOrKeyword("func name")

      if (cur === Token.doubleColon)
      {
        if (nullSafe) throw err("Null-safe call cannot be qname")
        return qname(target, methodName)
      }

      if (cur !== Token.lparen)
      {
        bareName := true
        if (cur === Token.id && peek === Token.fnEq)
        {
          bareName = false
          args.add(lambda1)
        }
        return toDotCall(methodName, args, bareName, nullSafe)
      }
    }

    numPartials := 0
    if (nl) throw err("opening call '(' paren cannot be on new line")
    consume(Token.lparen)
    if (cur !== Token.rparen)
    {
      while (true)
      {
        if (cur === Token.underbar)
        {
          ++numPartials
          args.add(null)
          consume
        }
        else
        {
          args.add(expr)
        }
        if (cur === Token.rparen) break
        consume(Token.comma)
      }
    }
    consume(Token.rparen)

    // trailing lambda
    if (!isEos && (cur === Token.id || cur === Token.lparen))
      args.add(lambda)

    call := isMethod ? toDotCall(methodName, args, false, nullSafe) : toCall(target, args)
    if (numPartials > 0)
    {
      if (nullSafe) throw err("Null-safe call cannot be partial")
      return PartialCall(call.func, call.args, numPartials)
    }
    else
      return call
  }

  ** Map target to decide is static call
  private Call toCall(Expr target, Expr[] args)
  {
    if (target.isTopNameType)
    {
      return StaticCall(target, "<init>", args)
    }
    else
    {
      return Call(target, args)
    }
  }

  ** Create DotCall vs StaticCall based on first arg
  private Call toDotCall(Str methodName, Expr[] args, Bool bareName, Bool nullSafe)
  {
    if (args.first.isTopNameType)
      return StaticCall(args[0], methodName, args[1..-1])
    else
      return DotCall(methodName, args, bareName, nullSafe)
  }

  **
  ** Indexing operation:
  **
  **     <index>  := "[" <expr> "]"
  **
  ** Convenience for "get" methodCall
  **
  private Expr index(Expr target)
  {
    consume(Token.lbracket)
    arg := expr
    consume(Token.rbracket)
    return DotCall("get", [target, arg], false)
  }

  **
  ** Indexing operation:
  **
  **     <trapCall> := ("->" | "?->") <idOrKeyword>
  **
  ** Convenience for "trap" methodCall
  **
  private Expr dictGet(Expr target, Bool nullSafe := false)
  {
    consume
    name := consumeIdOrKeyword("dict tag name")
    return TrapCall(target, name, nullSafe)
  }

//////////////////////////////////////////////////////////////////////////
// Lambda Expression
//////////////////////////////////////////////////////////////////////////

  **
  ** Lamdba
  **
  **     <lambda>    :=  <lambda-1> | <lambda-n>
  **     <lambda-1>  :=  <id> "=>" <expr>
  **     <lambda-n>  :=  "(" <params> ")" "=>" <expr>
  **
  private Fn lambda()
  {
    loc := curLoc
    if (cur === Token.id) return lambda1
    if (cur === Token.lparen)
    {
      expr := parenExpr
      if (expr is Fn) return expr
    }
    throw err("Expecting lambda expr", loc)
  }

  **
  ** Single parameter lambda:
  **
  **     <lambda-1>  :=  <id> "=>" <expr>
  **
  private Fn lambda1()
  {
    loc := curLoc
    params := [FnParam(consumeId("func parameter name"))]
    consume(Token.fnEq)
    return lambdaBody(loc, params)
  }

  **
  ** Expression grouped by parens which could be either:
  **
  **     <groupedExpr> :=  "(" <expr> ")"
  **     <lambda-n>    :=  "(" <params> ")" "=>" <expr>
  **
  private Expr parenExpr()
  {
    loc := curLoc
    consume(Token.lparen)

    // lambda "()=>" ...
    if (cur === Token.rparen && peek === Token.fnEq)
    {
      consume
      consume(Token.fnEq)
      return lambdaBody(loc, noParams)
    }

    // lambda "(id)=>..."
    if (cur === Token.id && peek === Token.rparen && peekPeek == Token.fnEq)
    {
      id := consumeId("func parameter name")
      consume
      consume(Token.fnEq)
      return lambdaBody(loc, [FnParam(id)])
    }

    // lambda "(id,...)=>..." or "(id:...)=>..."
    if (cur === Token.id && (peek === Token.comma || peek === Token.colon))
    {
      params := params()
      consume(Token.fnEq)
      return lambdaBody(loc, params)
    }

    // "(expr)" just normal expr grouped by parens
    expr := expr()
    consume(Token.rparen)
    return expr
  }

  **
  ** Parse lambda parameters, the lead `(` must already be consumed
  **
  protected FnParam[] params()
  {
    acc := FnParam[,]
    if (cur !== Token.rparen)
    {
      acc.add(param)
      while (cur === Token.comma)
      {
        consume
        acc.add(param)
      }
    }
    consume(Token.rparen)
    return acc
  }

  private FnParam param()
  {
    name := consumeId("func parameter name")
    if (cur !== Token.colon) return FnParam(name)
    consume
    return FnParam(name, expr)
  }

//////////////////////////////////////////////////////////////////////////
// Utils
//////////////////////////////////////////////////////////////////////////

  **
  ** Handle a lambda body with current token right after `=>`.
  ** This is a single point where we handle naming all our functions.
  **
  private Fn lambdaBody(FileLoc loc, FnParam[] params, Dict? topMeta := null)
  {
    outerName := enterFn

    // parse body and optimize out return if only or last expr
    body := optimizeLastReturn(expr)

    // create fn
    fn := topMeta != null ?
          TopFn(loc, curFuncName, topMeta, params, body) :
          Lambda(loc, curFuncName, params, body)

    curFuncName = outerName
    return fn
  }

  ** Figure out name of func being entered and return outer func name
  private Str? enterFn()
  {
    outerName := curFuncName
    if (curName != null) { curFuncName = curName; curName = null }
    else curFuncName = "anon-${++anonNum}"
    if (outerName != null) curFuncName = outerName + "." + curFuncName
    return outerName
  }

  private Expr optimizeLastReturn(Expr expr)
  {
    if (expr.type === ExprType.returnExpr) return ((Return)expr).expr
    if (expr.type === ExprType.block)
    {
      block := (Block)expr
      if (block.exprs.last.type == ExprType.returnExpr)
        return Block(block.exprs.dup.set(-1, optimizeLastReturn(block.exprs.last)))
    }
    return expr
  }

  protected SyntaxErr err(Str msg, FileLoc loc := curLoc) { SyntaxErr(msg, loc) }

  protected FileLoc curLoc() { FileLoc(tokenizer.startLoc.file, tokenizer.startLoc.line + curLine) }

//////////////////////////////////////////////////////////////////////////
// Char Reads
//////////////////////////////////////////////////////////////////////////

  protected Str consumeId(Str expected)
  {
    if (cur != Token.id) throw err("Expected $expected, not $curToStr")
    id := curVal
    consume
    return id
  }

  protected Str consumeIdOrKeyword(Str expected)
  {
    if (cur.keyword)
    {
      id := cur.symbol
      consume
      return id
    }
    return consumeId(expected)
  }

  protected Obj? consumeVal()
  {
    verify(Token.val)
    val := curVal
    consume
    return val
  }

  protected Void verify(Token expected)
  {
    if (cur == expected) return
    if (cur === Token.question) throw ternaryErr
    throw err("Expected $expected, not $curToStr")
  }

  private Void verifyEof()
  {
    if (cur === Token.eof) return
    if (cur === Token.question) throw ternaryErr
    throw err("Expecting end of file, not $curToStr")
  }

  private SyntaxErr ternaryErr() { err("Ternary operator 'x ? y : z' not supported (use if/else or ?:)") }

  private Str curToStr()
  {
    if (cur === Token.id) return "identifier '$curVal'"
    if (cur === Token.val) return "value " + Etc.toAxon(curVal)
    return cur.toStr
  }

  protected Void consume(Token? expected := null)
  {
    if (expected != null) verify(expected)

    nl             = curLine != peekLine

    cur            = peek
    curVal         = peekVal
    curLine        = peekLine

    peek           = peekPeek
    peekVal        = peekPeekVal
    peekLine       = peekPeekLine

    peekPeek       = tokenizer.next
    peekPeekVal    = tokenizer.val
    peekPeekLine   = tokenizer.line
  }

//////////////////////////////////////////////////////////////////////////
// Fields
//////////////////////////////////////////////////////////////////////////

  private const static Expr[] noArgs  := Expr#.emptyList
  private const static FnParam[] noParams := FnParam#.emptyList

  private Tokenizer tokenizer  // stream tokenizer

  Token cur  { private set }   // current token
  Obj? curVal { private set }  // current token value
  Int curLine  { private set } // current token line number
  private Int curIndent        // current token indentation
  private Bool nl := true      // if current first token on new line

  Token peek { private set }   // next token
  Obj? peekVal { private set } // next token value
  private Int peekLine         // next token line number

  private Token peekPeek       // next, next token
  private Obj? peekPeekVal     // next, next token value
  private Int peekPeekLine     // next, next token line

  private Str? curName         // if parsing define value
  private Str? curFuncName     // current name of base func
  private Int anonNum          // number of anonymous funcs
  private Bool inAxonParam
  private Expr[]? awaits       // awaits parsed or null if not allowed
  private Str[]? bindNames     // pattern binding names while parsing case
}


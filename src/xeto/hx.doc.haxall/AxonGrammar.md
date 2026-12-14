<!--
title:      Axon Grammar
author:     Brian Frank
created:    04 Sep 2009
copyright:  Copyright (c) 2009, SkyFoundry LLC
license:    Licensed under the Academic Free License version 3.0
-->

# Legend
Legend for BNF Grammar:

    :=      is defined as
    <x>     non-terminal
    "x"     literal
    'x'     char literal
    [x]     optional
    (x)     grouping
    s-e     inclusive char range
    x*      zero or more times
    x+      one or more times
    x|x     or


# Productions

    <topFunc>      :=  <lambda-n>

    <expr>         :=  <lambda> | <def> | <if> | <list> | <dict> | <do> |
                       <return> | <throw> | <tryCatch> | <switch> |
                       <defcomp> | <assignExpr>

    <do>           :=  "do" <exprs> "end"
    <exprs>        :=  <expr> (<exprSep> <expr>)*
    <exprSep>      :=  ";" | <nl>

    <var>          :=  <qname>
    <qname>        :=  [<id> "::" ] <id>

    <list>         :=  "[" <listItems> "]"
    <listItems>    :=  [ <expr> ("," <expr>)* [","] ]

    <dict>         :=  "{" <dictItems> "}"
    <dictItems>    :=  [ <dictItem> ("," <dictItem>)* [","] ]
    <dictItem>     :=  <dictVal> | <dictMarker> | <dictRemove>
    <dictVal>      :=  <idOrKeyword> ":" <expr>
    <dictMarker>   :=  <idOrKeyword>
    <dictRemove>   :=  "-" <idOrKeyword>

    <lambda>       :=  <lambda-1> | <lambda-n>
    <lambda-1>     :=  <id> "=>" <expr>
    <lambda-n>     :=  "(" <params> ")" "=>" <expr>
    <params>       :=  [<param> ("," <param>)*]
    <param>        :=  <id> [":" <expr>]

    <def>          :=  <id> ":" <expr>

    <if>           :=  "if" "(" <expr> ")" <expr> ["else" <expr>]

    <return>       :=  "return" <expr>

    <switch>       :=  "switch" "(" <expr> ")" <case>* [<default>] "end"
    <case>         :=  "case" <pattern> [<guard>] "=>" <expr>
    <guard>        :=  "if" "(" <expr> ")"
    <default>      :=  "default" "=>" <expr>
    <pattern>      :=  <orPattern> ["as" <id>]
    <orPattern>    :=  <primary> ("or" <primary>)*
    <primary>      :=  <dictPattern> | <enumItem> | <specName> [<dictPattern>] |
                       <rangeOrLit>
    <dictPattern>  :=  "{" [<slotPattern> ("," <slotPattern>)* [","]] "}"
    <slotPattern>  :=  (<idOrKeyword> | <str>) [":" <slotValue> ["?"]] ["as" <id>]
    <slotValue>    :=  <orPattern>  // without dict patterns
    <enumItem>     :=  <enumName> "." <idOrKeyword>
    <enumName>     :=  <specName>  // spec must be an Enum
    <specName>     :=  [<qnameLib> "::"] <typename>
    <rangeOrLit>   :=  <literal> [".." <literal>]

    <throw>        :=  "throw" <expr>
    <tryCatch>     :=  "try" <expr> "catch" ["(" <id> ")"] <expr>

    <defcomp>      :=  "compdef [<compcell>] [<do>] "end"
    <compcell>     :=  <id> ":" <dict>

    <assignExpr>   :=  <ternaryExpr> ("=" <assignExpr>)
    <ternaryExpr>  :=  <elvisExpr> ["?" <ternaryArm> ":" <ternaryArm>]
    <ternaryArm>   :=  <throw> | <ternaryExpr>
    <elvisExpr>    :=  <condOrExpr> ["?:" (<throw> | <condOrExpr>)]
    <condOrExpr>   :=  <condAndExpr> ("or" <condAndExpr>)*
    <condAndExpr>  :=  <compareExpr> ("and" <compareExpr>)*
    <compareExpr>  :=  <rangeExpr> (("==" | "!=" | "<" | "<=" |
                       ">=" | ">" | "<=>") <rangeExpr>)*
    <rangeExpr>    :=  <addExpr> ".." <addExpr>
    <addExpr>      :=  <multExpr> (("+" | "-") <multExpr>)*
    <multExpr>     :=  <unaryExpr> (("*" | "/") <unaryExpr>)*
    <unaryExpr>    :=  ("-" | "not") <termExpr> | <await>
    <await>        :=  "await" (<if> | <termExpr>)
    <termExpr>     :=  <termBase> <termChain>*
    <termBase>     :=  <var> | <typename> | <qname> | <groupedExpr> | <literal>
    <groupedExpr>  :=  "(" <expr> ")"

    <termChain>    :=  <call> | <dotCall> | <index> | <trapCall>
    <call>         :=  "(" [<callArg> ("," <callArg>)*] [<lambda>]
    <callArg>      :=  <expr> | "_"
    <dotCall>      :=  ("." | "?.") [<nl>] <qname> [<call> | <lambda-1>]
    <index>        :=  "[" <expr> "]"
    <trapCall>     :=  ("->" | "?->") <idOrKeyword>

    <qname>        :=  [<qnameLib> "::"] <qnameName>
    <qnameLib>     :=  <id> ("." <id>)*
    <qnameName>    :=  <idOrKeyword> | <typename>

    <literal>      :=  <null> | <bool> | <number> | <str> | <date> |
                       <time> | <month> | <recId>

    <idOrKeyword>  :=  <id> | <keyword>

    <keyword>      :=  "and" | "async" | "await" | "case" | "catch" | "const" |
                       "default" | "defcomp" | "deflinks" | "do" | "else" | "end" |
                       "false" | "for" | "if" | "let" | "not" | "null" | "or" |
                       "return" | "switch" | "throw" | "true" | "try" | "using"

# Tokens

    <bool>      :=  "true" | "false"
    <null>      :=  "null"
    <id>        :=  <idFirst> (<idRest>)*
    <idFirst>   :=  alphaLo
    <idRest>    :=  alphaLo | alphaHi | digit | '_'
    <typename>  :=  <alphaHi> (<idRest>)*
    <alphaLo>   :=  ('a' - 'z')
    <alphaHi>   :=  ('Z' - 'Z')
    <digit>     :=  ('0' - '9')
    <digits>    :=  <digit> (<digit> | "_")*
    <number>    :=  <hex> | <decimal>
    <hex>       :=  "0x" <hexDigit> (<hexDigit> | "_")*
    <hexDigit>  :=  ('a'-'f') | ('A'-'F') | digit
    <decimal>   :=  ["-"] <digits> ["." <digits>] [<exp>] [<unit>]
    <exp>       :=  "e"|"E" ["+"|"-"] <digits>
    <unit>      :=  <unitChar>*
    <unitChar>  :=  <alpha> | "%" | "_" | "/" | "$" | any char > 128  // see sys::Unit
    <str>       :=  see Fantom grammar (single line single quote, and multi-line triple quote)
    <date>      :=  yyyy-mm-dd
    <time>      :=  [h]h:mm[:ss[.fff]]  // hour and secs optional
    <month>     :=  yyyy-mm
    <ref>       :=  "@" refChar (refChar)*
    <symbol>    :=  "^" refChar (refChar)*
    <refChar>   :=  <alpha> | <digit> | '_' | ':' | '.' | '~' | '-'
    <nl>        :=  newline "\n"


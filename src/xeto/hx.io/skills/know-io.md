# Know Io

The io funcs read and write files, streams, and network resources.
Every io func takes a *handle* and most operations chain handle
transformers into read/write calls. All io funcs require admin.

# Handles

- `` `io/file.csv` ``: Uri into the project's io/ directory - the
  only writable file location; absolute paths and `..` escapes are
  rejected
- `"text"`: a Str is literal content, NOT a file path - forgetting
  the backticks silently reads your "filename" as content
- `` `https://host/path` ``: HTTP GET, read-only
- `` `ftp://host/file` ``: FTP read/write; credentials via
  `passwordSet("ftp://host/", "user:pass")`
- `` `fan://pod/file` ``: pod resource, read-only
- a rec dict: file content stored in folio, deleted with the rec
- `ioRandom(32)`: cryptographic random bytes

Handle transformers wrap another handle:

```axon
ioCharset(`io/f.txt`, "UTF-16BE")     // non-UTF-8 encoding
ioAppend(`io/log.txt`)                // append instead of replace
ioSkip(`io/f.csv`, {bom, lines:2})    // skip BOM/lines/chars/bytes
ioGzip(`io/data.csv.gz`)              // transparent gzip
ioZipEntry(`io/batch.zip`, `/a.csv`)  // one entry inside a zip
```

# Text

```axon
ioReadStr(`io/file.txt`)              // whole file (newlines → \n)
ioWriteStr("hello", `io/file.txt`)
ioStreamLines(`io/file.txt`).limit(100).collect
ioEachLine(`io/file.txt`, (line, num) => echo(line))
```

# CSV

```axon
ioReadCsv(`io/data.csv`)                    // grid
ioReadCsv(`io/data.csv`, {delimiter:"|"})
ioReadCsv(`io/data.csv`, {noHeader})        // cols named v0, v1...
ioStreamCsv(`io/data.csv`)                  // stream of dicts
ioEachCsv(`io/data.csv`, null, (cells, num) => echo(cells))  // raw Str[] cells
grid.ioWriteCsv(`io/out.csv`, {stripUnits, newline:"\r\n"})
```

CSV rules to remember:
- **Every value reads as a Str** - no automatic coercion; parse
  explicitly (`row->area.parseNumber`)
- Empty cells read as null, so `row->name` throws on an empty cell;
  use `row["name"]` for any column that may be empty
- Markers do not round-trip
- Header names are normalized to camelCase tag names; duplicates
  become `name`, `name_1`; blanks become `blank`

Import pipeline:

```axon
ioReadCsv(`io/sites.csv`).toRecList.map(row => diff(null, {
  dis: row["name"],
  area: row["sqft"]?.parseNumber?.as(1ft²),
  site}, {add})).commit
```

`toRecList` is required: `grid.map` must return a Dict per row, not
a diff.

# Zinc, Trio, and Xeto

Full type fidelity; use for haystack-to-haystack exchange:

```axon
ioReadZinc(`io/data.zinc`)
grid.ioWriteZinc(`io/out.zinc`)
ioReadTrio(`io/recs.trio`)
recs.ioWriteTrio(`io/out.trio`, {noSort})
ioReadXeto(`io/data.xeto`)
val.ioWriteXeto(`io/out.xeto`)
```

# JSON

```axon
ioReadJson(`io/data.json`)             // any JSON
ioReadJson("""{"a":1, "b":[true]}""")  // parse a JSON Str
ioReadHayson(`io/recs.json`)           // Hayson only (Haystack 4)
ioReadJson(handle, {v3})               // Haystack 3 decoding
ioReadJson(handle, {safeNames})        // "a.b" key → "a_b" (lossy!)
ioReadJsonGrid(`io/grid.json`)         // haystack grid JSON
val.ioWriteJson(`io/out.json`)
val.ioWriteJson(handle, {noEscapeUnicode})
```

- Any JSON decodes to dicts, lists, strings, numbers, and bools.
  Only a Hayson object with a `_kind` tag decodes to a Haystack type:
  `{"_kind":"date", "val":"2026-07-03"}` is a Date; a plain string
  stays a Str.  The `"d:2026-07-03"` string form is Haystack 3 and
  only decodes with `{v3}`
- JSON is not Axon: never paste raw JSON into an expr.  Pass it as a
  Str to `ioReadJson`
- `ioWriteJson` strips null tags entirely
- `safeNames` renames illegal keys irreversibly - keep the raw
  JSON if you need original keys

# HTTP Requests

`ioHttp(uri, method, headers, body, fn)` streams the response into
a callback:

```axon
ioHttp(`https://api.acme.com/sites`, "GET", null, null,
  (code, headers, body) => ioReadJson(body))

ioHttp(`https://api.acme.com/data`, "POST",
  {"Content-Type":"application/json", "Authorization": @password},
  payload.ioWriteJson(""),
  (code, headers, body) => code)
```

The header value `@password` resolves from the password store,
keeping secrets out of code.  No other ref works.  The password is
keyed by the uri's scheme, host, and port, a space, then the header
name:

```axon
passwordSet("https://api.acme.com/ Authorization", "Bearer abc123")
```

Response `headers` names are normalized to lower-case, so look up
with lower-case keys: `headers["content-type"]`. Names with dashes
are not valid tag names, so the Dict can't be used directly in a grid.

# File Management and Zip

```axon
ioDir(`io/`)                     // grid: uri, name, dir, size, mod
ioInfo(`io/data.csv`)            // one file's metadata
ioCreate(`io/newdir/`)           // dirs end with /
ioDelete(`io/old.csv`)           // recursive, no error if missing
ioCopy(`io/data.csv`, `io/copy.csv`, {overwrite})
ioMove(`io/copy.csv`, `io/moved.csv`)  // error if the target exists
ioZipDir(`io/batch.zip`)         // list entries
ioZipDir(`io/batch.zip`).each(e => ioZipEntry(`io/batch.zip`, e->path).ioReadCsv)
```

# Encoding and Digests

Results are handles, so chain them: `ioDigest(handle,
"SHA-256").ioToBase64`, `ioFromBase64(str).ioReadStr`. Also
`ioToBase64` (`{uri}` for URI-safe), `ioToHex`, `ioCrc`, `ioHmac`,
and `ioPbk`.

# Other Formats

- `grid.ioWriteExcel(`io/out.xls`)`: grid or list of grids (one
  worksheet each; name via grid meta `title`)
- `grid.ioWriteXml(handle)`; parse XML with the hx.xml lib:
  `xmlRead(handle)` then navigate with xmlElems/xmlElem/xmlAttr/xmlVal
- `grid.ioWriteHtml(handle)`: HTML table
- `ioWritePdf` / `ioWriteSvg` (SkySpark): render grid meta `view`
  ("table", "chart", "text", "fandoc") to document

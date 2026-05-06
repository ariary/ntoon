## decoder.nim -- Decode TOON string to JsonNode.

import std/[json, strutils]
import types, strhelpers

# ---------------------------------------------------------------------------
# Helper types
# ---------------------------------------------------------------------------

type
  Line = object
    raw: string
    depth: int
    content: string
    lineNum: int  # 1-based line number for error messages

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

proc toonError(msg: string, lineNum: int = 0): ref ToonError =
  if lineNum > 0:
    newException(ToonError, "Line " & $lineNum & ": " & msg)
  else:
    newException(ToonError, msg)

proc findFirstUnquoted(s: string, target: char): int =
  ## Find position of first unquoted occurrence of target char. -1 if not found.
  var inQuotes = false
  var i = 0
  while i < s.len:
    let c = s[i]
    if inQuotes:
      if c == '\\' and i + 1 < s.len:
        i += 2
        continue
      elif c == '"':
        inQuotes = false
    else:
      if c == '"':
        inQuotes = true
      elif c == target:
        return i
    i += 1
  return -1

proc findFirstUnquotedColon(s: string): int =
  findFirstUnquoted(s, ':')

proc parseLines(input: string, indentSize: int, strict: bool): seq[Line] =
  result = @[]
  let rawLines = input.split('\n')
  for i, raw in rawLines:
    if raw.len == 0:
      result.add(Line(raw: raw, depth: 0, content: "", lineNum: i + 1))
      continue

    var spaces = 0
    for c in raw:
      if c == ' ':
        spaces += 1
      elif c == '\t':
        if strict:
          raise toonError("Tab character in indentation", i + 1)
        spaces += 1
      else:
        break

    # Line is all whitespace -- treat as blank
    if spaces >= raw.len:
      result.add(Line(raw: raw, depth: 0, content: "", lineNum: i + 1))
      continue

    if strict and indentSize > 0 and spaces mod indentSize != 0:
      raise toonError("Indentation " & $spaces &
        " is not a multiple of indent size " & $indentSize, i + 1)

    let depth = if indentSize > 0: spaces div indentSize else: 0
    let content = raw[spaces .. ^1]
    result.add(Line(raw: raw, depth: depth, content: content, lineNum: i + 1))

type
  ArrayHeader = object
    success: bool
    key: string
    hasKey: bool
    length: int
    delimiter: Delimiter
    fields: seq[string]
    inlineContent: string

proc parseArrayHeader(content: string): ArrayHeader =
  result = ArrayHeader(success: false, delimiter: delimComma)
  var pos = 0

  var key = ""
  var hasKey = false
  if pos < content.len and content[pos] == '"':
    hasKey = true
    pos += 1
    var keyInner = ""
    while pos < content.len:
      if content[pos] == '\\' and pos + 1 < content.len:
        keyInner.add(content[pos])
        keyInner.add(content[pos + 1])
        pos += 2
      elif content[pos] == '"':
        pos += 1
        break
      else:
        keyInner.add(content[pos])
        pos += 1
    key = unescapeString(keyInner)
  elif pos < content.len and content[pos] != '[':
    hasKey = true
    let bracketPos = content.find('[', pos)
    if bracketPos < 0:
      return
    key = content[pos ..< bracketPos]
    pos = bracketPos

  if pos >= content.len or content[pos] != '[':
    return
  pos += 1

  var numStr = ""
  while pos < content.len and content[pos] in {'0'..'9'}:
    numStr.add(content[pos])
    pos += 1
  if numStr.len == 0:
    return

  let length = parseInt(numStr)

  var delimiter = delimComma
  if pos < content.len and content[pos] == '\t':
    delimiter = delimTab
    pos += 1
  elif pos < content.len and content[pos] == '|':
    delimiter = delimPipe
    pos += 1

  if pos >= content.len or content[pos] != ']':
    return
  pos += 1

  var fields: seq[string] = @[]
  if pos < content.len and content[pos] == '{':
    pos += 1
    var braceContent = ""
    var braceDepth = 1
    var inQ = false
    while pos < content.len and braceDepth > 0:
      let c = content[pos]
      if inQ:
        if c == '\\' and pos + 1 < content.len:
          braceContent.add(c)
          braceContent.add(content[pos + 1])
          pos += 2
          continue
        elif c == '"':
          inQ = false
      else:
        if c == '"':
          inQ = true
        elif c == '{':
          braceDepth += 1
        elif c == '}':
          braceDepth -= 1
          if braceDepth == 0:
            pos += 1
            break
      braceContent.add(c)
      pos += 1

    let dc = delimChar(delimiter)
    let rawFields = splitDelimitedValues(braceContent, dc)
    for f in rawFields:
      let stripped = f.strip()
      if stripped.len > 0 and stripped[0] == '"':
        if stripped.len >= 2 and stripped[^1] == '"':
          fields.add(unescapeString(stripped[1 ..< ^1]))
        else:
          fields.add(stripped)
      else:
        fields.add(stripped)

  if pos >= content.len or content[pos] != ':':
    return
  pos += 1

  let inline = if pos < content.len: content[pos .. ^1].strip() else: ""

  result = ArrayHeader(
    success: true,
    key: key,
    hasKey: hasKey,
    length: length,
    delimiter: delimiter,
    fields: fields,
    inlineContent: inline
  )

# ---------------------------------------------------------------------------
# Forward declarations
# ---------------------------------------------------------------------------

proc decodeObjectImpl(lines: seq[Line], idx: var int, depth: int,
                      opts: DecodeOptions): JsonNode
proc decodeArrayImpl(lines: seq[Line], idx: var int, depth: int,
                     header: ArrayHeader, opts: DecodeOptions): JsonNode
proc decodeListItemsImpl(lines: seq[Line], idx: var int, depth: int,
                         header: ArrayHeader, opts: DecodeOptions): JsonNode
proc decodeArrayFirstFieldImpl(lines: seq[Line], idx: var int, depth: int,
                               header: ArrayHeader, opts: DecodeOptions): JsonNode

# ---------------------------------------------------------------------------
# Key parsing helper
# ---------------------------------------------------------------------------

proc parseKeyFromRaw(rawKey: string, lineNum: int): string =
  if rawKey.len > 0 and rawKey[0] == '"':
    if rawKey.len >= 2 and rawKey[^1] == '"':
      return unescapeString(rawKey[1 ..< ^1])
    else:
      raise toonError("Unterminated quoted key", lineNum)
  else:
    return rawKey

# ---------------------------------------------------------------------------
# Sibling field parsing helper (shared by list item object parsing)
# ---------------------------------------------------------------------------

proc parseSiblingFields(obj: JsonNode, lines: seq[Line], idx: var int,
                        sibDepth: int, opts: DecodeOptions) =
  while idx < lines.len:
    if lines[idx].content.len == 0:
      idx += 1
      continue
    if lines[idx].depth != sibDepth:
      break
    let sibContent = lines[idx].content

    # Check if this could be a list item (starts with "- ")
    if sibContent.startsWith("- ") or sibContent == "-":
      break

    # Check if it's an array header
    let sibHeader = parseArrayHeader(sibContent)
    if sibHeader.success:
      idx += 1
      let sibArr = decodeArrayImpl(lines, idx, sibDepth, sibHeader, opts)
      obj[sibHeader.key] = sibArr
      continue

    let sibColonPos = findFirstUnquotedColon(sibContent)
    if sibColonPos < 0:
      break

    let sibKey = parseKeyFromRaw(sibContent[0 ..< sibColonPos].strip(),
                                 lines[idx].lineNum)
    let sibAfterColon = sibContent[sibColonPos + 1 .. ^1].strip()
    if sibAfterColon.len == 0:
      idx += 1
      if idx < lines.len and lines[idx].content.len > 0 and
         lines[idx].depth > sibDepth:
        obj[sibKey] = decodeObjectImpl(lines, idx, sibDepth + 1, opts)
      else:
        obj[sibKey] = newJObject()
    else:
      obj[sibKey] = parsePrimitiveToken(sibAfterColon)
      idx += 1

# ---------------------------------------------------------------------------
# Object decoding (spec 8)
# ---------------------------------------------------------------------------

proc decodeObjectImpl(lines: seq[Line], idx: var int, depth: int,
                      opts: DecodeOptions): JsonNode =
  var obj = newJObject()

  while idx < lines.len:
    let line = lines[idx]

    if line.content.len == 0:
      idx += 1
      continue

    if line.depth < depth:
      break

    if line.depth > depth:
      break

    let content = line.content

    # Try to parse as array header first
    let header = parseArrayHeader(content)
    if header.success:
      idx += 1
      var arr: JsonNode
      try:
        arr = decodeArrayImpl(lines, idx, depth, header, opts)
      except ToonError:
        raise
      obj[header.key] = arr
      continue

    # Parse as key: value
    var colonPos: int
    if content[0] == '"':
      var qPos = 1
      while qPos < content.len:
        if content[qPos] == '\\' and qPos + 1 < content.len:
          qPos += 2
        elif content[qPos] == '"':
          qPos += 1
          break
        else:
          qPos += 1
      colonPos = -1
      var searchPos = qPos
      while searchPos < content.len:
        if content[searchPos] == ':':
          colonPos = searchPos
          break
        elif content[searchPos] == ' ':
          searchPos += 1
        else:
          break
    else:
      colonPos = findFirstUnquotedColon(content)

    if colonPos < 0:
      if opts.strict:
        raise toonError("Expected key-value pair (missing colon)", line.lineNum)
      idx += 1
      continue

    let key = parseKeyFromRaw(content[0 ..< colonPos].strip(), line.lineNum)

    let afterColon = content[colonPos + 1 .. ^1]
    let value = afterColon.strip()

    if value.len == 0:
      idx += 1
      if idx < lines.len and lines[idx].content.len > 0 and lines[idx].depth > depth:
        obj[key] = decodeObjectImpl(lines, idx, depth + 1, opts)
      else:
        obj[key] = newJObject()
    else:
      obj[key] = parsePrimitiveToken(value)
      idx += 1

  return obj

# ---------------------------------------------------------------------------
# Array decoding (spec 9)
# ---------------------------------------------------------------------------

proc decodeArrayImpl(lines: seq[Line], idx: var int, depth: int,
                     header: ArrayHeader, opts: DecodeOptions): JsonNode =
  let dc = delimChar(header.delimiter)

  # Inline primitive array (spec 9.1)
  if header.inlineContent.len > 0:
    let values = splitDelimitedValues(header.inlineContent, dc)
    if opts.strict and values.len != header.length:
      raise toonError("Array length mismatch: header says " & $header.length &
        " but found " & $values.len & " values", lines[idx - 1].lineNum)
    var arr = newJArray()
    for v in values:
      arr.add(parsePrimitiveToken(v))
    return arr

  # Empty array
  if header.length == 0:
    return newJArray()

  # Tabular array (spec 9.3)
  if header.fields.len > 0:
    var arr = newJArray()
    let rowDepth = depth + 1
    var rowCount = 0
    while idx < lines.len:
      if lines[idx].content.len == 0:
        # Blank line: if we already have enough rows, the array has ended
        if rowCount >= header.length:
          break
        if opts.strict:
          raise toonError("Blank line inside array", lines[idx].lineNum)
        idx += 1
        continue

      if lines[idx].depth < rowDepth:
        break
      if lines[idx].depth > rowDepth:
        break

      let rowContent = lines[idx].content

      # Row disambiguation
      let delimPos = findFirstUnquoted(rowContent, dc)
      let colonPos = findFirstUnquotedColon(rowContent)

      var isRow = true
      if colonPos < 0 and delimPos < 0:
        isRow = true
      elif colonPos < 0:
        isRow = true
      elif delimPos < 0:
        isRow = false
      else:
        isRow = delimPos < colonPos

      if not isRow:
        break

      let values = splitDelimitedValues(rowContent, dc)
      if opts.strict and values.len != header.fields.len:
        raise toonError("Tabular row width mismatch: expected " &
          $header.fields.len & " fields but got " & $values.len,
          lines[idx].lineNum)
      var rowObj = newJObject()
      for fi in 0 ..< min(values.len, header.fields.len):
        rowObj[header.fields[fi]] = parsePrimitiveToken(values[fi])
      for fi in values.len ..< header.fields.len:
        rowObj[header.fields[fi]] = newJNull()
      arr.add(rowObj)
      rowCount += 1
      idx += 1

    if opts.strict and rowCount != header.length:
      raise toonError("Array length mismatch: header says " & $header.length &
        " but found " & $rowCount & " rows", lines[idx - 1].lineNum)
    return arr

  # List / expanded array (spec 9.4)
  return decodeListItemsImpl(lines, idx, depth, header, opts)

proc decodeListItemsImpl(lines: seq[Line], idx: var int, depth: int,
                         header: ArrayHeader, opts: DecodeOptions): JsonNode =
  var arr = newJArray()
  let itemDepth = depth + 1
  var itemCount = 0

  while idx < lines.len:
    if lines[idx].content.len == 0:
      # Blank line: if we already have enough items, the array has ended
      if itemCount >= header.length:
        break
      if opts.strict:
        raise toonError("Blank line inside array", lines[idx].lineNum)
      idx += 1
      continue

    if lines[idx].depth < itemDepth:
      break
    if lines[idx].depth > itemDepth:
      break

    let content = lines[idx].content

    if not content.startsWith("- ") and content != "-":
      break

    if content == "-":
      arr.add(newJObject())
      itemCount += 1
      idx += 1
      continue

    let afterHyphen = content[2 .. ^1]

    # Check if it's an array header
    let innerHeader = parseArrayHeader(afterHyphen)
    if innerHeader.success:
      idx += 1

      if innerHeader.hasKey:
        # Object item with array as first field (spec 10)
        var obj = newJObject()
        let firstArr = decodeArrayFirstFieldImpl(lines, idx, depth, innerHeader, opts)
        obj[innerHeader.key] = firstArr

        # Parse sibling fields at itemDepth + 1
        parseSiblingFields(obj, lines, idx, itemDepth + 1, opts)

        arr.add(obj)
        itemCount += 1
        continue
      else:
        # Array item (arrays of arrays)
        let innerArr = decodeArrayImpl(lines, idx, itemDepth, innerHeader, opts)
        arr.add(innerArr)
        itemCount += 1
        continue

    # Check for colon (object item with first field on hyphen line)
    let colonPos = findFirstUnquotedColon(afterHyphen)
    if colonPos >= 0:
      var obj = newJObject()

      let firstKey = parseKeyFromRaw(afterHyphen[0 ..< colonPos].strip(),
                                     lines[idx].lineNum)
      let firstAfterColon = afterHyphen[colonPos + 1 .. ^1].strip()
      idx += 1

      if firstAfterColon.len == 0:
        if idx < lines.len and lines[idx].content.len > 0 and
           lines[idx].depth > itemDepth + 1:
          obj[firstKey] = decodeObjectImpl(lines, idx, itemDepth + 2, opts)
        elif idx < lines.len and lines[idx].content.len > 0 and
             lines[idx].depth == itemDepth + 1:
          obj[firstKey] = decodeObjectImpl(lines, idx, itemDepth + 1, opts)
        else:
          obj[firstKey] = newJObject()
      else:
        obj[firstKey] = parsePrimitiveToken(firstAfterColon)

      # Parse sibling fields at itemDepth + 1
      parseSiblingFields(obj, lines, idx, itemDepth + 1, opts)

      arr.add(obj)
      itemCount += 1
      continue

    # Primitive item
    arr.add(parsePrimitiveToken(afterHyphen))
    itemCount += 1
    idx += 1

  if opts.strict and itemCount != header.length:
    raise toonError("Array length mismatch: header says " & $header.length &
      " but found " & $itemCount & " items", 0)

  return arr

# ---------------------------------------------------------------------------
# Array first field (spec 10)
# ---------------------------------------------------------------------------

proc decodeArrayFirstFieldImpl(lines: seq[Line], idx: var int, depth: int,
                               header: ArrayHeader, opts: DecodeOptions): JsonNode =
  let dc = delimChar(header.delimiter)
  let hyphenDepth = depth + 1

  # Inline values
  if header.inlineContent.len > 0:
    let values = splitDelimitedValues(header.inlineContent, dc)
    if opts.strict and values.len != header.length:
      raise toonError("Array length mismatch: header says " & $header.length &
        " but found " & $values.len & " values", lines[idx - 1].lineNum)
    var arr = newJArray()
    for v in values:
      arr.add(parsePrimitiveToken(v))
    return arr

  if header.length == 0:
    return newJArray()

  # Tabular first field: rows at hyphenDepth + 2
  if header.fields.len > 0:
    var arr = newJArray()
    let rowDepth = hyphenDepth + 2
    var rowCount = 0
    while idx < lines.len:
      if lines[idx].content.len == 0:
        if opts.strict:
          raise toonError("Blank line inside array", lines[idx].lineNum)
        idx += 1
        continue
      if lines[idx].depth != rowDepth:
        break

      let rowContent = lines[idx].content
      let values = splitDelimitedValues(rowContent, dc)
      if opts.strict and values.len != header.fields.len:
        raise toonError("Tabular row width mismatch", lines[idx].lineNum)
      var rowObj = newJObject()
      for fi in 0 ..< min(values.len, header.fields.len):
        rowObj[header.fields[fi]] = parsePrimitiveToken(values[fi])
      for fi in values.len ..< header.fields.len:
        rowObj[header.fields[fi]] = newJNull()
      arr.add(rowObj)
      rowCount += 1
      idx += 1

    if opts.strict and rowCount != header.length:
      raise toonError("Array length mismatch: header says " & $header.length &
        " but found " & $rowCount & " rows", 0)
    return arr

  # Non-tabular first field array
  let subHeader = ArrayHeader(
    success: true,
    key: "",
    length: header.length,
    delimiter: header.delimiter,
    fields: @[],
    inlineContent: ""
  )
  return decodeListItemsImpl(lines, idx, hyphenDepth + 1, subHeader, opts)

# ---------------------------------------------------------------------------
# Root form detection and public API (spec 5)
# ---------------------------------------------------------------------------

proc decode*(input: string, opts: DecodeOptions = defaultDecodeOptions()): JsonNode =
  let lines = parseLines(input, opts.indent, opts.strict)

  var nonEmptyLines: seq[int] = @[]
  for i, line in lines:
    if line.content.len > 0:
      nonEmptyLines.add(i)

  if nonEmptyLines.len == 0:
    return newJObject()

  let firstIdx = nonEmptyLines[0]
  let firstContent = lines[firstIdx].content
  let firstDepth = lines[firstIdx].depth

  # Root array header (starts with '[' at depth 0)
  if firstDepth == 0:
    let header = parseArrayHeader(firstContent)
    if header.success and not header.hasKey:
      var idx = firstIdx + 1
      return decodeArrayImpl(lines, idx, 0, header, opts)

  # Single primitive (no colon, no array header, only one non-empty line)
  if nonEmptyLines.len == 1 and firstDepth == 0:
    let colonPos = findFirstUnquotedColon(firstContent)
    let header = parseArrayHeader(firstContent)
    if colonPos < 0 and not header.success:
      return parsePrimitiveToken(firstContent)

  # Multiple root primitives (strict mode error)
  if opts.strict and firstDepth == 0:
    let colonPos = findFirstUnquotedColon(firstContent)
    let header = parseArrayHeader(firstContent)
    if colonPos < 0 and not header.success:
      var rootCount = 0
      for i in nonEmptyLines:
        if lines[i].depth == 0:
          rootCount += 1
      if rootCount > 1:
        raise toonError("Multiple root primitives in strict mode")

  # Otherwise -> object
  var idx = firstIdx
  return decodeObjectImpl(lines, idx, 0, opts)

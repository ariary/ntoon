## encoder.nim -- Encode JsonNode to TOON string.

import std/[json, strutils]
import types, strhelpers

# ---------------------------------------------------------------------------
# Forward declarations for mutually recursive procs
# ---------------------------------------------------------------------------

proc encodeObject(node: JsonNode, depth: int,
                  opts: EncodeOptions, lines: var seq[string])
proc encodeArray(node: JsonNode, key: string, depth: int,
                 opts: EncodeOptions, lines: var seq[string],
                 hasKey: bool = false)
proc encodeListItem(node: JsonNode, depth: int,
                    opts: EncodeOptions, lines: var seq[string])

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

proc indent(depth: int, opts: EncodeOptions): string =
  repeat(' ', depth * opts.indent)

proc isPrimitive(node: JsonNode): bool =
  node.kind in {JNull, JBool, JInt, JFloat, JString}

proc allPrimitive(arr: JsonNode): bool =
  ## Returns true if every element of arr is a primitive.
  for elem in arr:
    if not isPrimitive(elem):
      return false
  return true

proc isTabular(arr: JsonNode): seq[string] =
  ## If arr is tabular (all elements are objects with the same keys, all
  ## values primitive), returns the field names from the first object.
  ## Otherwise returns an empty seq.
  if arr.len == 0:
    return @[]
  for elem in arr:
    if elem.kind != JObject:
      return @[]
  # Get keys from first object
  let first = arr[0]
  if first.len == 0:
    return @[]
  var keys: seq[string] = @[]
  for k, v in first:
    keys.add(k)
    if not isPrimitive(v):
      return @[]
  # Check all objects have same keys and all values are primitive
  for i in 1 ..< arr.len:
    let obj = arr[i]
    if obj.len != keys.len:
      return @[]
    for k in keys:
      if not obj.hasKey(k):
        return @[]
      if not isPrimitive(obj[k]):
        return @[]
  return keys

proc isArrayOfArrays(arr: JsonNode): bool =
  ## Returns true if every element of arr is an array.
  if arr.len == 0:
    return false
  for elem in arr:
    if elem.kind != JArray:
      return false
  return true

proc encodeInlineArray(arr: JsonNode, opts: EncodeOptions): string =
  ## Encode an array's values as a delimiter-separated inline string.
  var parts: seq[string] = @[]
  for elem in arr:
    parts.add(encodePrimitive(elem, opts.delimiter))
  return parts.join($opts.delimiter)

# ---------------------------------------------------------------------------
# Object encoding (spec 8)
# ---------------------------------------------------------------------------

proc encodeObject(node: JsonNode, depth: int,
                  opts: EncodeOptions, lines: var seq[string]) =
  let prefix = indent(depth, opts)
  for k, v in node:
    let encodedKey = encodeKey(k)
    if isPrimitive(v):
      lines.add(prefix & encodedKey & ": " & encodePrimitive(v, opts.delimiter))
    elif v.kind == JObject:
      if v.len == 0:
        lines.add(prefix & encodedKey & ":")
      else:
        lines.add(prefix & encodedKey & ":")
        encodeObject(v, depth + 1, opts, lines)
    elif v.kind == JArray:
      encodeArray(v, k, depth, opts, lines, hasKey = true)

# ---------------------------------------------------------------------------
# Array encoding (spec 9)
# ---------------------------------------------------------------------------

proc encodeArray(node: JsonNode, key: string, depth: int,
                 opts: EncodeOptions, lines: var seq[string],
                 hasKey: bool = false) =
  let prefix = indent(depth, opts)

  # Empty array
  if node.len == 0:
    let header = formatHeader(0, key = key, delimiter = opts.delimiter,
                              hasKey = hasKey)
    lines.add(prefix & header)
    return

  # Check for tabular (spec 9.3)
  let tabularFields = isTabular(node)
  if tabularFields.len > 0:
    let header = formatHeader(node.len, key = key, fields = tabularFields,
                              delimiter = opts.delimiter, hasKey = hasKey)
    lines.add(prefix & header)
    let rowPrefix = indent(depth + 1, opts)
    for elem in node:
      var vals: seq[string] = @[]
      for field in tabularFields:
        vals.add(encodePrimitive(elem[field], opts.delimiter))
      lines.add(rowPrefix & vals.join($opts.delimiter))
    return

  # Check for all-primitive inline (spec 9.1)
  if allPrimitive(node):
    let header = formatHeader(node.len, key = key, delimiter = opts.delimiter,
                              hasKey = hasKey)
    let vals = encodeInlineArray(node, opts)
    lines.add(prefix & header & " " & vals)
    return

  # Check for arrays-of-arrays (spec 9.2)
  if isArrayOfArrays(node):
    let header = formatHeader(node.len, key = key, delimiter = opts.delimiter,
                              hasKey = hasKey)
    lines.add(prefix & header)
    let itemPrefix = indent(depth + 1, opts)
    for elem in node:
      if elem.len == 0:
        let innerHeader = formatHeader(0, delimiter = opts.delimiter)
        lines.add(itemPrefix & "- " & innerHeader)
      elif allPrimitive(elem):
        let innerHeader = formatHeader(elem.len, delimiter = opts.delimiter)
        let vals = encodeInlineArray(elem, opts)
        lines.add(itemPrefix & "- " & innerHeader & " " & vals)
      else:
        # Nested non-primitive inner array -- expanded list
        let innerHeader = formatHeader(elem.len, delimiter = opts.delimiter)
        lines.add(itemPrefix & "- " & innerHeader)
        for inner in elem:
          encodeListItem(inner, depth + 2, opts, lines)
    return

  # Mixed/non-uniform (spec 9.4)
  let header = formatHeader(node.len, key = key, delimiter = opts.delimiter,
                            hasKey = hasKey)
  lines.add(prefix & header)
  for elem in node:
    encodeListItem(elem, depth + 1, opts, lines)

# ---------------------------------------------------------------------------
# List item encoding (spec 10)
# ---------------------------------------------------------------------------

proc encodeListItem(node: JsonNode, depth: int,
                    opts: EncodeOptions, lines: var seq[string]) =
  let prefix = indent(depth, opts)

  if isPrimitive(node):
    lines.add(prefix & "- " & encodePrimitive(node, opts.delimiter))
    return

  if node.kind == JArray:
    # Array as list item
    if node.len == 0:
      let header = formatHeader(0, delimiter = opts.delimiter)
      lines.add(prefix & "- " & header)
    elif allPrimitive(node):
      let header = formatHeader(node.len, delimiter = opts.delimiter)
      let vals = encodeInlineArray(node, opts)
      lines.add(prefix & "- " & header & " " & vals)
    else:
      let header = formatHeader(node.len, delimiter = opts.delimiter)
      lines.add(prefix & "- " & header)
      for elem in node:
        encodeListItem(elem, depth + 1, opts, lines)
    return

  if node.kind == JObject:
    if node.len == 0:
      lines.add(prefix & "-")
      return

    # Object as list item (spec 10)
    # First field gets the "- " prefix, siblings at depth, nested at depth+1
    var first = true
    for k, v in node:
      let encodedKey = encodeKey(k)
      if first:
        first = false
        if isPrimitive(v):
          lines.add(prefix & "- " & encodedKey & ": " &
                    encodePrimitive(v, opts.delimiter))
        elif v.kind == JObject:
          if v.len == 0:
            lines.add(prefix & "- " & encodedKey & ":")
          else:
            lines.add(prefix & "- " & encodedKey & ":")
            encodeObject(v, depth + 1, opts, lines)
        elif v.kind == JArray:
          # First field is an array
          if v.len == 0:
            let header = formatHeader(0, key = k, delimiter = opts.delimiter,
                                      hasKey = true)
            lines.add(prefix & "- " & header)
          else:
            let tabFields = isTabular(v)
            if tabFields.len > 0:
              # Tabular first field: rows at depth+2, siblings at depth+1
              let header = formatHeader(v.len, key = k, fields = tabFields,
                                        delimiter = opts.delimiter,
                                        hasKey = true)
              lines.add(prefix & "- " & header)
              let rowPrefix = indent(depth + 2, opts)
              for elem in v:
                var vals: seq[string] = @[]
                for field in tabFields:
                  vals.add(encodePrimitive(elem[field], opts.delimiter))
                lines.add(rowPrefix & vals.join($opts.delimiter))
            elif allPrimitive(v):
              # Inline primitive array
              let header = formatHeader(v.len, key = k,
                                        delimiter = opts.delimiter,
                                        hasKey = true)
              let vals = encodeInlineArray(v, opts)
              lines.add(prefix & "- " & header & " " & vals)
            else:
              # Expanded non-primitive first field array
              let header = formatHeader(v.len, key = k,
                                        delimiter = opts.delimiter,
                                        hasKey = true)
              lines.add(prefix & "- " & header)
              for elem in v:
                encodeListItem(elem, depth + 2, opts, lines)
      else:
        # Sibling fields at depth+1 (one indent from the hyphen line)
        let sibPrefix = indent(depth + 1, opts)
        if isPrimitive(v):
          lines.add(sibPrefix & encodedKey & ": " &
                    encodePrimitive(v, opts.delimiter))
        elif v.kind == JObject:
          if v.len == 0:
            lines.add(sibPrefix & encodedKey & ":")
          else:
            lines.add(sibPrefix & encodedKey & ":")
            encodeObject(v, depth + 2, opts, lines)
        elif v.kind == JArray:
          encodeArray(v, k, depth + 1, opts, lines, hasKey = true)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

proc encode*(node: JsonNode, opts: EncodeOptions = defaultEncodeOptions()): string =
  ## Encode a JsonNode to a TOON string.
  if isPrimitive(node):
    return encodePrimitive(node, opts.delimiter)

  if node.kind == JObject:
    if node.len == 0:
      return ""
    var lines: seq[string] = @[]
    encodeObject(node, 0, opts, lines)
    return lines.join("\n")

  if node.kind == JArray:
    if node.len == 0:
      return formatHeader(0, delimiter = opts.delimiter)
    var lines: seq[string] = @[]
    encodeArray(node, "", 0, opts, lines, hasKey = false)
    return lines.join("\n")

  return ""

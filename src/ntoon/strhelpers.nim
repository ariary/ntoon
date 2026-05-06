## strhelpers.nim -- String-level helpers for TOON encoding/decoding.
##
## Implements escaping (spec 7.1), key encoding (spec 7.3), value quoting
## (spec 7.2), primitive encoding/parsing, delimiter-aware splitting, and
## array header formatting.

import std/[json, strutils, math]
import types

# ---------------------------------------------------------------------------
# Escaping (spec 7.1)
# ---------------------------------------------------------------------------

proc escapeString*(s: string): string =
  ## Escape a string for TOON output. Only the five spec escapes are produced:
  ## \\, \", \n, \r, \t.
  result = newStringOfCap(s.len)
  for c in s:
    case c
    of '\\': result.add("\\\\")
    of '"':  result.add("\\\"")
    of '\n': result.add("\\n")
    of '\r': result.add("\\r")
    of '\t': result.add("\\t")
    else:    result.add(c)

proc unescapeString*(s: string): string =
  ## Unescape a TOON string. Only the five spec escapes are accepted.
  ## Raises ToonError on invalid escape sequences.
  result = newStringOfCap(s.len)
  var i = 0
  while i < s.len:
    if s[i] == '\\':
      if i + 1 >= s.len:
        raise newException(ToonError, "Trailing backslash in string")
      case s[i + 1]
      of '\\': result.add('\\')
      of '"':  result.add('"')
      of 'n':  result.add('\n')
      of 'r':  result.add('\r')
      of 't':  result.add('\t')
      else:
        raise newException(ToonError,
          "Invalid escape sequence: \\" & s[i + 1])
      i += 2
    else:
      result.add(s[i])
      i += 1

# ---------------------------------------------------------------------------
# Key encoding (spec 7.3)
# ---------------------------------------------------------------------------

proc isUnquotedKey*(key: string): bool =
  ## Returns true if `key` can appear unquoted in TOON output.
  ## Must match ^[A-Za-z_][A-Za-z0-9_.]*$
  if key.len == 0:
    return false
  let first = key[0]
  if not (first in {'A'..'Z', 'a'..'z', '_'}):
    return false
  for i in 1 ..< key.len:
    let c = key[i]
    if not (c in {'A'..'Z', 'a'..'z', '0'..'9', '_', '.'}):
      return false
  return true

proc encodeKey*(key: string): string =
  ## Encode a key for TOON output. Returns the key unquoted if allowed,
  ## otherwise wraps it in double quotes with escaping.
  if isUnquotedKey(key):
    return key
  return "\"" & escapeString(key) & "\""

# ---------------------------------------------------------------------------
# Value quoting (spec 7.2)
# ---------------------------------------------------------------------------

const structuralChars = {':', '"', '\\', '[', ']', '{', '}', '\n', '\r', '\t'}

proc needsQuoting*(s: string, activeDelimiter: Delimiter): bool =
  ## Returns true if the string value must be quoted in TOON output.
  # Empty string must be quoted
  if s.len == 0:
    return true
  # Leading or trailing whitespace
  if s[0] == ' ' or s[^1] == ' ':
    return true
  # Reserved words (case-sensitive per spec 7.2)
  if s == "true" or s == "false" or s == "null":
    return true
  # Starts with hyphen/minus
  if s[0] == '-':
    return true
  # Numeric-like: check if it would parse as a number
  if s.len > 0 and s[0] in {'0'..'9'}:
    return true
  # Contains structural chars
  for c in s:
    if c in structuralChars:
      return true
  # Contains the active delimiter character
  let dc = delimChar(activeDelimiter)
  for c in s:
    if c == dc: return true
  return false

# ---------------------------------------------------------------------------
# Primitive encoding
# ---------------------------------------------------------------------------

proc expandExponentNotation(s: string): string =
  ## Convert a string like "1e+20" or "9.5e-3" to decimal notation.
  let ePos = s.find({'e', 'E'})
  if ePos < 0:
    return s
  let mantissa = s[0 ..< ePos]
  let exponent = parseInt(s[ePos + 1 .. ^1])
  var negative = false
  var digits = ""
  var dotPos = -1
  var startIdx = 0
  if mantissa[0] == '-':
    negative = true
    startIdx = 1
  for i in startIdx ..< mantissa.len:
    if mantissa[i] == '.':
      dotPos = digits.len
    else:
      digits.add(mantissa[i])
  if dotPos < 0:
    dotPos = digits.len
  let newDotPos = dotPos + exponent
  if newDotPos <= 0:
    result = "0."
    for i in 0 ..< -newDotPos:
      result.add('0')
    result.add(digits)
  elif newDotPos >= digits.len:
    result = digits
    for i in 0 ..< newDotPos - digits.len:
      result.add('0')
  else:
    result = digits[0 ..< newDotPos] & "." & digits[newDotPos .. ^1]
  if negative:
    result = "-" & result

proc formatCanonicalFloat(f: float64): string =
  ## Format a float canonically for TOON output:
  ## - No exponent notation
  ## - No trailing zeros
  ## - Whole-number floats lose the decimal point (14.0 -> "14")
  ## - -0 becomes 0
  ## - NaN/Infinity become "null"
  if f.isNaN or f == Inf or f == -Inf:
    return "null"
  # Handle -0
  if f == 0.0 and copySign(1.0, f) < 0.0:
    return "0"
  if f == 0.0:
    return "0"
  # Use $ which gives 16 significant digits with correct rounding
  var s = $f
  # Expand exponent notation to decimal
  if 'e' in s or 'E' in s:
    s = expandExponentNotation(s)
  # Strip trailing zeros after decimal point
  if '.' in s:
    var last = s.len - 1
    while last > 0 and s[last] == '0':
      dec last
    if s[last] == '.':
      result = s[0 ..< last]
    else:
      result = s[0 .. last]
  else:
    result = s

proc encodePrimitive*(node: JsonNode, activeDelimiter: Delimiter): string =
  ## Encode a JsonNode primitive to its TOON string representation.
  case node.kind
  of JNull:
    return "null"
  of JBool:
    return if node.getBool: "true" else: "false"
  of JInt:
    return $node.getInt
  of JFloat:
    return formatCanonicalFloat(node.getFloat)
  of JString:
    let s = node.getStr
    if needsQuoting(s, activeDelimiter):
      return "\"" & escapeString(s) & "\""
    else:
      return s
  of JObject, JArray:
    raise newException(ToonError,
      "encodePrimitive called with non-primitive node kind: " & $node.kind)

# ---------------------------------------------------------------------------
# Delimiter-aware splitting
# ---------------------------------------------------------------------------

proc splitDelimitedValues*(line: string, delim: char): seq[string] =
  ## Split a line by the given delimiter, respecting quoted strings.
  ## Quotes inside quoted strings can be escaped with backslash.
  result = @[]
  var current = ""
  var inQuotes = false
  var i = 0
  while i < line.len:
    let c = line[i]
    if inQuotes:
      if c == '\\' and i + 1 < line.len:
        # Escaped character inside quotes -- keep the backslash and next char
        current.add(c)
        current.add(line[i + 1])
        i += 2
        continue
      elif c == '"':
        current.add(c)
        inQuotes = false
      else:
        current.add(c)
    else:
      if c == '"':
        current.add(c)
        inQuotes = true
      elif c == delim:
        result.add(current.strip())
        current = ""
      else:
        current.add(c)
    i += 1
  result.add(current.strip())

# ---------------------------------------------------------------------------
# Primitive parsing
# ---------------------------------------------------------------------------

proc isValidNumber(s: string): bool =
  ## Check if a string is a valid TOON number (no forbidden leading zeros).
  ## Forbidden: "05", "007", "-05". Allowed: "0", "0.5", "-0.5".
  if s.len == 0:
    return false
  var idx = 0
  # Optional leading minus
  if s[idx] == '-':
    idx += 1
    if idx >= s.len:
      return false
  # Check for forbidden leading zeros: digit starts with 0 and next is digit
  if idx < s.len and s[idx] == '0' and idx + 1 < s.len and
      s[idx + 1] in {'0'..'9'}:
    return false
  # Must start with digit
  if idx >= s.len or s[idx] notin {'0'..'9'}:
    return false
  # Integer part
  while idx < s.len and s[idx] in {'0'..'9'}:
    idx += 1
  var isFloat = false
  # Optional fractional part
  if idx < s.len and s[idx] == '.':
    isFloat = true
    idx += 1
    if idx >= s.len or s[idx] notin {'0'..'9'}:
      return false
    while idx < s.len and s[idx] in {'0'..'9'}:
      idx += 1
  # Optional exponent part
  if idx < s.len and s[idx] in {'e', 'E'}:
    isFloat = true
    idx += 1
    if idx < s.len and s[idx] in {'+', '-'}:
      idx += 1
    if idx >= s.len or s[idx] notin {'0'..'9'}:
      return false
    while idx < s.len and s[idx] in {'0'..'9'}:
      idx += 1
  return idx == s.len

proc parsePrimitiveToken*(token: string): JsonNode =
  ## Parse a TOON primitive token string into a JsonNode.
  ## - Quoted strings (starting with ") -> JString (unescaped)
  ## - true/false -> JBool
  ## - null -> JNull
  ## - Valid numbers -> JInt or JFloat
  ## - Everything else -> JString
  if token.len == 0:
    return newJString("")

  # Quoted string
  if token[0] == '"':
    if token.len < 2 or token[^1] != '"':
      raise newException(ToonError, "Unterminated quoted string: " & token)
    let inner = token[1 ..< ^1]
    return newJString(unescapeString(inner))

  # Boolean and null
  if token == "true":
    return newJBool(true)
  if token == "false":
    return newJBool(false)
  if token == "null":
    return newJNull()

  # Numbers
  if isValidNumber(token):
    # Determine if int or float
    if '.' in token or 'e' in token or 'E' in token:
      try:
        return newJFloat(parseFloat(token))
      except ValueError:
        return newJString(token)
    else:
      try:
        return newJInt(parseBiggestInt(token))
      except ValueError:
        return newJString(token)

  # Everything else is a string
  return newJString(token)

# ---------------------------------------------------------------------------
# Array header formatting
# ---------------------------------------------------------------------------

proc formatHeader*(length: int, key: string = "", fields: seq[string] = @[],
                   delimiter: Delimiter = delimComma,
                   hasKey: bool = false): string =
  ## Format a TOON array header line.
  ## Examples:
  ##   formatHeader(3) -> "[3]:"
  ##   formatHeader(2, key = "items", hasKey = true) -> "items[2]:"
  ##   formatHeader(2, fields = @["name", "age"]) -> "[2]{name,age}:"
  ##   formatHeader(2, fields = @["name", "age"], delimiter = delimPipe) ->
  ##     "[2]{name|age}:"
  ##   formatHeader(2, fields = @["first name"]) -> "[2]{\"first name\"}:"
  result = ""
  if hasKey:
    result.add(encodeKey(key))
  result.add("[" & $length & delimiterSymbol(delimiter) & "]")
  if fields.len > 0:
    let delimStr = $delimiter
    result.add("{")
    for i, field in fields:
      if i > 0:
        result.add(delimStr)
      result.add(encodeKey(field))
    result.add("}")
  result.add(":")

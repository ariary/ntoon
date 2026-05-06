## types.nim -- Core types for the ntoon library.

type
  Delimiter* = enum
    delimComma = ","
    delimTab = "\t"
    delimPipe = "|"

  EncodeOptions* = object
    indent*: int
    delimiter*: Delimiter

  DecodeOptions* = object
    indent*: int
    strict*: bool

  ToonError* = object of CatchableError

proc defaultEncodeOptions*(): EncodeOptions =
  EncodeOptions(indent: 2, delimiter: delimComma)

proc defaultDecodeOptions*(): DecodeOptions =
  DecodeOptions(indent: 2, strict: true)

proc delimiterSymbol*(d: Delimiter): string =
  ## Returns the symbol placed inside brackets to declare this delimiter.
  ## Comma is the default and has no symbol.
  case d
  of delimComma: ""
  of delimTab: "\t"
  of delimPipe: "|"

proc delimChar*(d: Delimiter): char =
  case d
  of delimComma: ','
  of delimTab: '\t'
  of delimPipe: '|'

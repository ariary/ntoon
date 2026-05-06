## types.nim -- Core types for the ntoon library.

type
  Delimiter* = enum
    delimComma = ","
    delimTab = "\t"
    delimPipe = "|"

  EncodeOptions* = object
    delimiter*: Delimiter
    strict*: bool

  DecodeOptions* = object
    strict*: bool

  ToonError* = object of CatchableError

proc initEncodeOptions*(delimiter: Delimiter = delimComma,
                        strict: bool = true): EncodeOptions =
  EncodeOptions(delimiter: delimiter, strict: strict)

proc initDecodeOptions*(strict: bool = true): DecodeOptions =
  DecodeOptions(strict: strict)

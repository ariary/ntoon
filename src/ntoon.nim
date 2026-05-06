## ntoon -- Token-Oriented Object Notation (TOON) encoder/decoder for Nim.
##
## Encode:
##   let toon = encode(%*{"name": "Ada", "tags": ["nim", "dev"]})
##
## Decode:
##   let json = decode("name: Ada\ntags[2]: nim,dev")

import std/json
export json

import ntoon/types
export types

import ntoon/encoder
export encode

import ntoon/decoder
export decode

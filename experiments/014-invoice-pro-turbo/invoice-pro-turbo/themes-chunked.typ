#import "theme-din5008.typ": make-din5008-document
#import "core.typ": render-line-items-chunked

#let DIN-5008(..args) = metadata((
  document: make-din5008-document(..args),
  line-items: render-line-items-chunked,
))

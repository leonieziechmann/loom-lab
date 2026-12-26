#import "core.typ": make-native-din5008, render-line-items-chunked

#let DIN-5008(..args) = metadata((
  document: make-native-din5008(..args),
  line-items: render-line-items-chunked,
))

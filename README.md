# Spevník CASD

An iOS songbook app for the Church of Adventists of the Seventh Day (Cirkev
adventistov siedmeho dňa) hymnals: *Spievajme Hospodinovi* (SH), its Czech
counterpart *Zpívejme Hospodinu* (ZH), and the older *Písně Sionské* (PS).

Songs are bundled as JSON (`spevnik-casd/Resources/spevnik-{sh,zh,ps}.json`),
seeded into a [SwiftData](https://developer.apple.com/documentation/swiftdata)
store on first launch, and re-seeded whenever `songBookDataVersion` (in
`JSONSongsParsing.swift`) changes — bump it by hand whenever the bundled data
is edited. `references.json` carries cross-songbook links (language versions,
old/new hymnal numbers, melody relations) shown in the song detail. Browse the
numbered list, then swipe through songs in a full-screen pager.

## Requirements

- Xcode 16 or later
- iOS 18 or later (SwiftData)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

## Building

The Xcode project is not checked in — it is generated from `project.yml`:

```sh
xcodegen generate
open spevnik-casd.xcodeproj
```

Re-run `xcodegen generate` after adding or removing source files.

## Contact

milan.nosal@gmail.com

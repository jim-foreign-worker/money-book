// swift-tools-version: 5.9
import PackageDescription

// Sparkle 은 공식 저장소의 정해진 버전만 쓴다(올릴 때는 릴리스 노트를 보고 이 줄을 바꾼다).
let package = Package(
  name: "mac_updater",
  platforms: [.macOS("10.15")],
  products: [.library(name: "mac-updater", targets: ["mac_updater"])],
  dependencies: [.package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")],
  targets: [
    .target(name: "mac_updater", dependencies: [.product(name: "Sparkle", package: "Sparkle")])
  ]
)

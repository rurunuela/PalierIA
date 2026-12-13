# Palier IA

Palier IA is a native macOS learning lab for understanding generative AI step by step. It makes local and cloud-backed workflows observable: hardware capabilities, tokens, context windows, prompt composition, model comparison, and MLX experiments.

> This repository contains source code, tests, and public technical documentation only. Product planning, internal tickets, agent instructions, credentials, downloaded models, and build artefacts are deliberately excluded.

## Highlights

- Native SwiftUI app for macOS on Apple silicon.
- Local capability diagnostics for Apple Intelligence and MLX.
- Interactive prompt, token, context-window, and comparison exercises.
- Explicit model downloads: no model is downloaded when the app launches.
- A reusable `PalierKit` Swift package with deterministic unit tests.

## Requirements

- Apple-silicon Mac
- macOS 26.4 or later
- Xcode 27 or later
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

Apple Intelligence exercises also require Apple Intelligence to be enabled and its system model to be available. MLX requires Xcode's Metal toolchain; install it when needed:

```sh
xcodebuild -downloadComponent MetalToolchain
```

## Build and test

```sh
xcodegen generate
xcodebuild -resolvePackageDependencies -scheme PalierIA -clonedSourcePackagesDirPath .build/SourcePackages
xcodebuild -scheme PalierIA -destination 'platform=macOS' -derivedDataPath DerivedData -clonedSourcePackagesDirPath .build/SourcePackages build
xcodebuild -scheme PalierIA -destination 'platform=macOS' -derivedDataPath DerivedData -clonedSourcePackagesDirPath .build/SourcePackages test
open DerivedData/Build/Products/Debug/PalierIA.app
```

The project is generated from `project.yml`; do not edit `PalierIA.xcodeproj/project.pbxproj` manually. Select your own development team in Xcode before signing a local build. The app runs in the App Sandbox and requests only outgoing network access.

## Repository layout

| Path | Purpose |
| --- | --- |
| `App/Application` | App entry point, navigation, and presentation mode |
| `App/Features` | SwiftUI screens, grouped by diagnostics, engines, prompts, labs, and settings |
| `App/PreviewSupport` | Static SwiftUI previews used for the public documentation |
| `Packages/PalierKit` | Domain models, diagnostics, engine integrations, prompting, and lab logic |
| `AppTests`, `AppUITests` | App and UI tests |
| `docs/TECHNICAL_OVERVIEW.md` | Architecture and documented mock screens |

## Privacy and network behaviour

Diagnostic information is collected locally. Model generation tests are initiated only by a user action. The first MLX test can download the selected model and stores it in the local cache. Unit tests require neither network access, Apple Intelligence, nor model weights.

## Documentation

Read the [technical overview](docs/TECHNICAL_OVERVIEW.md) for the architecture and rendered SwiftUI documentation screens.

# Technical Overview

Palier IA is a SwiftUI macOS application that turns common generative-AI concepts into observable, guided exercises. The UI is intentionally separated from the reusable `PalierKit` domain package.

## Screens

The following screenshots are static SwiftUI previews. They document the intended public interface without requiring a network connection, Apple Intelligence, or a downloaded model.

### Capability dashboard

![Static SwiftUI preview of the capability dashboard](images/diagnostic-dashboard-preview.png)

The dashboard groups the local checks that determine whether the Mac can run an exercise: Apple Intelligence availability, the MLX runtime, and available memory. The production diagnostic screen reads the corresponding local capabilities when the user opens it.

### Prompt composition

![Static SwiftUI preview of prompt composition](images/prompt-composer-preview.png)

The prompt workflow keeps the instruction, execution settings, and final prepared prompt visible at once. This makes the transformation from a teaching exercise to a model input explicit.

## Architecture

```text
SwiftUI application
├── Application       app lifecycle, navigation, projection mode
├── Features          diagnostics, engines, prompts, labs, settings
└── PalierKit         platform and domain logic
    ├── Diagnostics   Apple/MLX/hardware observations and stores
    ├── Engines       local and remote model integration
    ├── Prompting     token, context, prompt and document logic
    └── Labs          teaching exercises and comparison state
```

`App` owns presentation and user interaction. `PalierKit` owns platform probes, domain models, state used by exercises, and integrations such as MLX and Hugging Face. This boundary keeps the app screens lightweight and makes the core logic independently testable.

## Data flow and safety

- Capability probes run locally and report their observations to the UI.
- Network-backed engines require an explicit user action and use settings provided by the user.
- MLX weights are never downloaded at launch. A download is confirmed from the interface and cached locally by the runtime.
- Unit tests use deterministic fixtures; they do not depend on network access, Apple Intelligence, or MLX model weights.

## Development workflow

`project.yml` is the project definition. Run `xcodegen generate` after changing target configuration or source layout, then build and test with the commands in the repository README. The generated Xcode project must not be edited by hand.

The screenshot sources live in `App/PreviewSupport/PublicDocumentationPreviews.swift`. Render them in Xcode's Preview canvas whenever the documentation UI needs to be refreshed.

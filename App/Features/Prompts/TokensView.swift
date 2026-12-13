import PalierKit
import SwiftUI

struct TokensView: View {
    @State private var store = TokenizationStore()

    var body: some View {
        @Bindable var store = store

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                TokensIntroduction()
                TokenInputCard(
                    text: $store.text,
                    selectedEngineID: $store.selectedEngineID,
                    engines: store.engines,
                    wordCount: store.wordCount,
                    selectFrench: { store.text = TokenizationExamples.french },
                    selectEnglish: { store.text = TokenizationExamples.english },
                    analyze: { Task { await store.analyze() } },
                    isAnalyzing: store.isAnalyzing
                )

                if store.reports.isEmpty {
                    ContentUnavailableView(
                        "Aucune analyse",
                        systemImage: "text.word.spacing",
                        description: Text("Choisissez un exemple ou saisissez un texte, puis lancez l’analyse.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 180)
                } else {
                    ForEach(store.reports) { report in
                        TokenizationReportCard(report: report, wordCount: store.wordCount)
                    }
                }

                TokenTextComparisonCard(
                    leftText: $store.comparisonLeftText,
                    rightText: $store.comparisonRightText,
                    selectedEngineID: $store.selectedEngineID,
                    isVoteMode: $store.isVoteMode,
                    engines: store.engines,
                    comparison: store.textComparison,
                    leftWordCount: store.comparisonLeftWordCount,
                    rightWordCount: store.comparisonRightWordCount,
                    isVoteRevealed: store.isVoteRevealed,
                    isAnalyzing: store.isAnalyzing,
                    compare: { Task { await store.compareTexts() } },
                    reveal: store.revealVote
                )
                .onChange(of: store.isVoteMode) { _, enabled in
                    if enabled { store.hideVote() }
                }
            }
            .padding(28)
            .frame(maxWidth: 1050)
            .frame(maxWidth: .infinity)
        }
        .background(.quaternary.opacity(0.3))
        .navigationTitle("Tokens")
    }
}

private struct TokensIntroduction: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Voir ce que lit le modèle", systemImage: "text.word.spacing")
                .font(.largeTitle.bold())
            Text("Comparez le nombre de tokens selon le moteur. Le découpage détaillé apparaît seulement lorsque le tokenizer le rend disponible.")
                .font(.title3)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TokenInputCard: View {
    @Binding var text: String
    @Binding var selectedEngineID: String
    let engines: [TokenizationEngineOption]
    let wordCount: Int
    let selectFrench: () -> Void
    let selectEnglish: () -> Void
    let analyze: () -> Void
    let isAnalyzing: Bool

    var body: some View {
        GroupBox("Texte à analyser") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Modèle", selection: $selectedEngineID) {
                    ForEach(engines) { engine in
                        Text(engine.name).tag(engine.id)
                    }
                }
                HStack {
                    Button("Exemple français", action: selectFrench)
                    Button("Exemple anglais", action: selectEnglish)
                    Spacer()
                    Text("\(wordCount) mots · \(text.count) caractères")
                        .foregroundStyle(.secondary)
                }

                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .frame(minHeight: 110)
                    .padding(6)
                    .background(.background, in: .rect(cornerRadius: 8))
                    .accessibilityLabel("Texte à analyser")

                Button("Analyser la tokenisation", systemImage: "play.fill", action: analyze)
                    .buttonStyle(.borderedProminent)
                    .disabled(text.isEmpty || isAnalyzing)
            }
            .padding(.top, 8)
        }
    }
}

private struct TokenTextComparisonCard: View {
    @Binding var leftText: String
    @Binding var rightText: String
    @Binding var selectedEngineID: String
    @Binding var isVoteMode: Bool
    let engines: [TokenizationEngineOption]
    let comparison: TokenizationComparison?
    let leftWordCount: Int
    let rightWordCount: Int
    let isVoteRevealed: Bool
    let isAnalyzing: Bool
    let compare: () -> Void
    let reveal: () -> Void

    var body: some View {
        GroupBox("Comparer deux textes") {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Picker("Modèle", selection: $selectedEngineID) {
                        ForEach(engines) { engine in
                            Text(engine.name).tag(engine.id)
                        }
                    }
                    Toggle("Mode vote", isOn: $isVoteMode)
                        .toggleStyle(.switch)
                }
                HStack(alignment: .top, spacing: 14) {
                    ComparisonTextEditor(title: "Texte A", text: $leftText, wordCount: leftWordCount)
                    ComparisonTextEditor(title: "Texte B", text: $rightText, wordCount: rightWordCount)
                }
                HStack {
                    Button("Comparer", systemImage: "arrow.left.arrow.right", action: compare)
                        .buttonStyle(.borderedProminent)
                        .disabled(leftText.isEmpty || rightText.isEmpty || isAnalyzing)
                    if isVoteMode, comparison != nil, !isVoteRevealed {
                        Button("Révéler les résultats", systemImage: "eye", action: reveal)
                    }
                }
                if let comparison {
                    if isVoteMode && !isVoteRevealed {
                        Label("Résultats masqués : faites votre estimation avant de révéler le compte.", systemImage: "eye.slash")
                            .foregroundStyle(.secondary)
                    } else {
                        ComparisonResults(
                            comparison: comparison,
                            leftWordCount: leftWordCount,
                            rightWordCount: rightWordCount
                        )
                    }
                }
            }
            .padding(.top, 8)
        }
    }
}

private struct ComparisonTextEditor: View {
    let title: LocalizedStringResource
    @Binding var text: String
    let wordCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text("\(wordCount) mots · \(text.count) caractères")
                    .font(.caption).foregroundStyle(.secondary)
            }
            TextEditor(text: $text)
                .font(.body.monospaced())
                .frame(minHeight: 120)
                .padding(6)
                .background(.background, in: .rect(cornerRadius: 8))
        }
        .frame(maxWidth: .infinity)
    }
}

private struct ComparisonResults: View {
    let comparison: TokenizationComparison
    let leftWordCount: Int
    let rightWordCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack(alignment: .top, spacing: 14) {
                result(title: "Texte A", report: comparison.french, wordCount: leftWordCount)
                result(title: "Texte B", report: comparison.english, wordCount: rightWordCount)
            }
            Label("Écart : \(difference)", systemImage: "equal.square")
                .font(.headline.monospacedDigit())
        }
    }

    private func result(
        title: LocalizedStringResource,
        report: TokenizationReport,
        wordCount: Int
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            switch report.outcome {
            case .unavailable(let message):
                Text(message).foregroundStyle(.orange)
            case .success(let measurement, _):
                Text("\(measurement.count) tokens")
                    .font(.title2.bold().monospacedDigit())
                Text("\(ratio(report, wordCount: wordCount)) token/mot")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.secondary.opacity(0.06), in: .rect(cornerRadius: 8))
    }

    private var difference: String {
        guard let value = comparison.tokenDifference else { return "indisponible" }
        return value == 0 ? "0 token" : "\(value.formatted(.number.sign(strategy: .always()))) tokens"
    }

    private func ratio(_ report: TokenizationReport, wordCount: Int) -> String {
        report.tokensPerWord(wordCount: wordCount)?
            .formatted(.number.precision(.fractionLength(2))) ?? "—"
    }
}

private struct TokenizationReportCard: View {
    let report: TokenizationReport
    let wordCount: Int

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 14) {
                Label(report.engineName, systemImage: engineSymbol)
                    .font(.title3.bold())

                switch report.outcome {
                case .unavailable(let message):
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                case .success(let measurement, let pieces):
                    metrics(measurement)
                    if let pieces {
                        Divider()
                        Text("Découpage public")
                            .font(.headline)
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 110), spacing: 8)],
                            alignment: .leading,
                            spacing: 8
                        ) {
                            ForEach(pieces) { piece in
                                TokenPieceView(piece: piece)
                            }
                        }
                    } else {
                        Label(
                            "Ce moteur fournit le compte exact, mais pas son découpage interne.",
                            systemImage: "eye.slash"
                        )
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func metrics(_ measurement: TokenMeasurement) -> some View {
        HStack(spacing: 28) {
            metric("Mots", value: wordCount.formatted())
            metric("Tokens", value: measurement.count.formatted())
            metric("Mesure", value: measurement.accuracy == .exact ? "Exacte" : "Estimée")
            metric(
                "Caractères/token",
                value: report.charactersPerToken?.formatted(.number.precision(.fractionLength(2))) ?? "—"
            )
            metric(
                "Tokens/mot",
                value: report.tokensPerWord(wordCount: wordCount)?
                    .formatted(.number.precision(.fractionLength(2))) ?? "—"
            )
        }
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.monospacedDigit().bold())
        }
    }

    private var engineSymbol: String {
        report.engine.id.hasPrefix("apple") ? "apple.logo" : "cpu"
    }
}

private struct TokenPieceView: View {
    let piece: TokenPiece

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(piece.value.isEmpty ? "∅" : piece.value)
                .font(.body.monospaced())
                .lineLimit(1)
            Text("ID \(piece.tokenID)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tokenColor.opacity(0.13), in: .rect(cornerRadius: 7))
        .overlay {
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(tokenColor.opacity(0.45))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Token \(piece.position + 1), \(piece.value), identifiant \(piece.tokenID)")
    }

    private var tokenColor: Color {
        piece.position.isMultiple(of: 2) ? .teal : .indigo
    }
}

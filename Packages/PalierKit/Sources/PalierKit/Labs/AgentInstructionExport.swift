import Foundation

public struct AgentInstructionSection: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let content: String
}

public struct AgentInstructionExport: Sendable, Equatable {
    public let stableSections: [AgentInstructionSection]
    public let userMessage: String
    public let notice: String?

    public var instructionsMarkdown: String {
        let body = stableSections.map { section in
            "## \(section.title)\n\n\(AgentInstructionExporter.escapeMarkdown(section.content))"
        }.joined(separator: "\n\n")
        return body.isEmpty
            ? "# Instructions de l’agent\n\n_Aucune instruction stable n’a été identifiée. Complétez cette section manuellement._"
            : "# Instructions de l’agent\n\n\(body)"
    }

    public var userMessageMarkdown: String {
        "# Message utilisateur\n\n\(AgentInstructionExporter.escapeMarkdown(userMessage))"
    }

    public var fullMarkdown: String {
        let warning = notice.map { "> Remarque : \($0)\n\n" } ?? ""
        return "\(warning)\(instructionsMarkdown)\n\n---\n\n\(userMessageMarkdown)\n"
    }
}

public struct AgentInstructionExporter: Sendable {
    public static let stableBlockIDs = ["role", "contexte", "contraintes", "format", "exemples"]

    public init() {}

    public func export(blocks: [PromptComposerBlock]) -> AgentInstructionExport {
        let enabled = blocks.filter {
            $0.isEnabled && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let byID = Dictionary(uniqueKeysWithValues: enabled.map { ($0.id, $0) })
        let stable = Self.stableBlockIDs.compactMap { id -> AgentInstructionSection? in
            guard let block = byID[id] else { return nil }
            return .init(id: block.id, title: block.name, content: block.text)
        }
        let task = byID["tache"]?.text ?? ""
        let notice: String?
        if stable.isEmpty {
            notice = "Ce prompt n’est pas structuré en blocs stables. Le message reste exportable, mais les instructions doivent être complétées manuellement."
        } else if task.isEmpty {
            notice = "Aucune tâche variable n’est renseignée. Ajoutez le message que l’utilisateur adressera à l’agent."
        } else {
            notice = nil
        }
        return .init(stableSections: stable, userMessage: task, notice: notice)
    }

    public func exportUnstructured(_ prompt: String) -> AgentInstructionExport {
        .init(
            stableSections: [],
            userMessage: prompt,
            notice: "Ce prompt n’est pas structuré en blocs stables. Le message reste exportable, mais les instructions doivent être complétées manuellement."
        )
    }

    public static func escapeMarkdown(_ text: String) -> String {
        var escaped = text.replacingOccurrences(of: "\\", with: "\\\\")
        for character in ["`", "*", "_", "{", "}", "[", "]", "<", ">", "#", "+", "-", "!", "|"] {
            escaped = escaped.replacingOccurrences(of: character, with: "\\\(character)")
        }
        return escaped
    }

    public static func unescapeMarkdown(_ text: String) -> String {
        var result = ""
        var iterator = text.makeIterator()
        while let character = iterator.next() {
            if character == "\\", let next = iterator.next() { result.append(next) }
            else { result.append(character) }
        }
        return result
    }
}

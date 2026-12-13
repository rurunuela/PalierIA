import Foundation
import Testing
@testable import PalierKit

@Test func bundledPromptTechniqueCatalogContainsModuleTwoContent() throws {
    let catalog = try PromptTechniqueCatalogLoader().loadBundled()

    #expect(catalog.version == 1)
    #expect(catalog.langue == "fr-FR")
    #expect(catalog.blocs.count == 6)
    #expect(catalog.techniques.count == 9)
    #expect(catalog.alertes.count == 4)
    #expect(catalog.escalierDemo.paliers.map(\.palier) == [0, 1, 2, 3, 4, 5])
    #expect(catalog.technique(id: "few-shot")?.demo == "D10")
    #expect(catalog.technique(id: "meta-prompt")?.demo == "D11")
    #expect(catalog.technique(id: "ancrage-document")?.demo == "D12")
    #expect(catalog.technique(id: "question-ouverte")?.demo == "D13")
}

@Test func everyCatalogReferenceAndRegularExpressionIsValidated() throws {
    let catalog = try PromptTechniqueCatalogLoader().loadBundled()
    let blockIDs = Set(catalog.blocs.map(\.id))

    #expect(catalog.techniques.flatMap(\.blocs).allSatisfy(blockIDs.contains))
    #expect(catalog.escalierDemo.paliers.flatMap(\.blocs).allSatisfy(blockIDs.contains))
}

@Test func unsupportedCatalogVersionIsRejected() throws {
    let data = try mutatedBundledCatalog { $0["version"] = 99 }

    #expect(throws: PromptTechniqueCatalogError.unsupportedVersion(99)) {
        try PromptTechniqueCatalogLoader().load(data: data)
    }
}

@Test func duplicateTechniqueIdentifierIsRejected() throws {
    let data = try mutatedBundledCatalog { root in
        var techniques = root["techniques"] as! [[String: Any]]
        techniques[1]["id"] = techniques[0]["id"]
        root["techniques"] = techniques
    }

    #expect(throws: PromptTechniqueCatalogError.duplicateIdentifier(kind: "les techniques", id: "zero-shot")) {
        try PromptTechniqueCatalogLoader().load(data: data)
    }
}

@Test func unknownBlockReferenceIsRejected() throws {
    let data = try mutatedBundledCatalog { root in
        var techniques = root["techniques"] as! [[String: Any]]
        techniques[0]["blocs"] = ["bloc-absent"]
        root["techniques"] = techniques
    }

    #expect(throws: PromptTechniqueCatalogError.unknownBlock(
        reference: "bloc-absent",
        owner: "La technique zero-shot"
    )) {
        try PromptTechniqueCatalogLoader().load(data: data)
    }
}

@Test func staircaseMustContainSixCumulativeSteps() throws {
    let data = try mutatedBundledCatalog { root in
        var staircase = root["escalier_demo"] as! [String: Any]
        var steps = staircase["paliers"] as! [[String: Any]]
        steps.removeLast()
        staircase["paliers"] = steps
        root["escalier_demo"] = staircase
    }

    #expect(throws: PromptTechniqueCatalogError.invalidStaircase(
        "les six paliers doivent être numérotés de 0 à 5."
    )) {
        try PromptTechniqueCatalogLoader().load(data: data)
    }
}

@Test func invalidDetectionRegularExpressionIsRejected() throws {
    let data = try mutatedBundledCatalog { root in
        var alerts = root["alertes"] as! [[String: Any]]
        alerts[1]["motifs"] = ["("]
        root["alertes"] = alerts
    }

    #expect(throws: PromptTechniqueCatalogError.invalidPattern(owner: "l’alerte question-fermee", pattern: "(")) {
        try PromptTechniqueCatalogLoader().load(data: data)
    }
}

private func mutatedBundledCatalog(
    mutation: (inout [String: Any]) -> Void
) throws -> Data {
    let data = try PromptTechniqueCatalogLoader().bundledData()
    var root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    mutation(&root)
    return try JSONSerialization.data(withJSONObject: root, options: [.sortedKeys])
}

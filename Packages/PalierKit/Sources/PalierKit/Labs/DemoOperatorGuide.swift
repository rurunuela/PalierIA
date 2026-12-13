import Foundation

public struct DemoOperatorScenario: Identifiable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let duration: String
    public let objective: String
    public let tool: String
    public let settings: [String]
    public let exactInputs: [String]
    public let steps: [String]
    public let observations: [String]
    public let fallback: String
    public let fallbackAssetLocation: String
    public let palierFunctions: [String]

    public init(
        id: String,
        title: String,
        duration: String,
        objective: String,
        tool: String,
        settings: [String],
        exactInputs: [String],
        steps: [String],
        observations: [String],
        fallback: String,
        fallbackAssetLocation: String,
        palierFunctions: [String] = []
    ) {
        self.id = id
        self.title = title
        self.duration = duration
        self.objective = objective
        self.tool = tool
        self.settings = settings
        self.exactInputs = exactInputs
        self.steps = steps
        self.observations = observations
        self.fallback = fallback
        self.fallbackAssetLocation = fallbackAssetLocation
        self.palierFunctions = palierFunctions
    }
}

public enum DemoOperatorGuide {
    public static let preparationChecklist = [
        "Désactiver l’entraînement dans Le Chat et dans les réglages API séparés.",
        "Vérifier les modèles MLX installés et tester Ministral 3B Instruct.",
        "Tester l’agent Le Chat D14 de bout en bout : création, utilisation et modification.",
        "Préparer l’extrait CRPA D12 et garder le PDF du livre III à portée de main.",
        "Vérifier les captures ou vidéos de secours sans message réel d’usager.",
        "Activer le mode projection avant l’arrivée du public."
    ]

    public static let scenarios: [DemoOperatorScenario] = [
        .init(
            id: "D1", title: "Tokenisation et vote", duration: "~5 min",
            objective: "Montrer qu’un token n’est ni un mot ni une lettre, et que le français coûte plus cher que l’anglais.",
            tool: "Palier IA · Tokens · tokenizer Ministral 3B",
            settings: ["Tokenizer exact du modèle MLX", "Mode vote activé avant la révélation", "Découpage token par token"],
            exactInputs: [
                "Préfecture de la région Île-de-France",
                "Votre dossier est en cours d'instruction ; le délai de traitement est de deux mois.",
                "Your application is being processed; the processing time is two months.",
                "anticonstitutionnellement", "1 234 567,89 €", "SGAR"
            ],
            steps: ["Faire voter la salle sur la première phrase, puis révéler.", "Afficher tokens, mots et découpage coloré.", "Comparer français et anglais côte à côte.", "Tester le mot rare, le nombre et l’acronyme."],
            observations: ["Le français utilise davantage de tokens pour un sens comparable.", "Les mots rares et les nombres sont fragmentés.", "SGAR est découpé."],
            fallback: "Afficher les captures préparées du vote, du découpage et de la comparaison.",
            fallbackAssetLocation: "À fournir localement : Replis/D1-tokenisation.pdf",
            palierFunctions: ["✅ Comparaison de tokenisation entre moteurs", "✅ Tokenizer Mistral exact", "✅ Découpage coloré", "✅ Ratio tokens / mots", "✅ Comparaison côte à côte", "✅ Mode vote"]
        ),
        .init(
            id: "D2", title: "Modèle de base contre instruct", duration: "~4 min",
            objective: "Montrer qu’un modèle de base continue du texte, tandis que l’ajustement instruct lui apprend à répondre.",
            tool: "Palier IA · Ministral 3B Base puis Instruct",
            settings: ["Température 0,7", "80 tokens maximum", "Base sans modèle de conversation", "Instruct avec modèle de conversation"],
            exactInputs: ["Question : qu'est-ce qu'une préfecture ?\n", "Un usager demande pourquoi son dossier prend du retard. Réponse :"],
            steps: ["Envoyer le texte brut au modèle Base.", "Rejouer au besoin deux ou trois fois.", "Envoyer la même entrée au modèle Instruct avec chat template."],
            observations: ["Le Base peut continuer une FAQ ou produire du hors sujet.", "L’Instruct répond directement à la question."],
            fallback: "Relancer le Base deux ou trois fois, puis utiliser les captures si nécessaire.",
            fallbackAssetLocation: "À fournir localement : Replis/D2-base-instruct.pdf",
            palierFunctions: ["✅ Sélection du modèle Base", "✅ Chat template activable", "✅ Nombre maximal de tokens", "✅ Streaming"]
        ),
        .init(
            id: "D3", title: "Date de coupure et recherche web", duration: "~4 min",
            objective: "Montrer que la recherche web est un outil de l’assistant qui complète les connaissances figées du modèle.",
            tool: "Palier IA local, puis Le Chat sans et avec recherche web",
            settings: ["Ministral 3B local", "Le Chat : nouvelle conversation sans recherche", "Puis recherche web activée avec sources"],
            exactInputs: ["Quel est le dernier modèle publié par Mistral AI ?"],
            steps: ["Interroger Ministral 3B local.", "Interroger Le Chat sans recherche.", "Activer la recherche web et afficher les sources."],
            observations: ["Les réponses sans outil peuvent être périmées.", "La recherche actualise la réponse et affiche ses sources.", "La recherche appartient à l’assistant, pas au modèle."],
            fallback: "Utiliser les captures préparées, cette démonstration dépendant du réseau.",
            fallbackAssetLocation: "À fournir localement : Replis/D3-recherche-web.pdf",
            palierFunctions: ["✅ Réponse locale", "✅ Badge « Local — rien ne quitte le Mac »"]
        ),
        .init(
            id: "D4", title: "Tirages multiples", duration: "~4 min",
            objective: "Rendre visibles le non-déterminisme et l’effet de la température.",
            tool: "Palier IA · Non-déterminisme · Ministral 3B Instruct",
            settings: ["5 tirages à température 0,2", "5 tirages à température 1,0", "Bonus : température 0 ou graine fixe"],
            exactInputs: ["Propose un objet de courriel pour répondre à un usager dont le dossier est en retard."],
            steps: ["Lancer cinq tirages à 0,2.", "Relancer cinq tirages à 1,0.", "Activer température 0 ou graine fixe et comparer."],
            observations: ["Faible variation à basse température.", "Variation plus forte à haute température.", "Le mode déterministe produit des sorties identiques."],
            fallback: "Afficher la capture des trois séries de tirages.",
            fallbackAssetLocation: "À fournir localement : Replis/D4-tirages.pdf",
            palierFunctions: ["✅ Non-déterminisme", "✅ N = 5 réglable", "✅ Curseur de température", "✅ Comparaison des sorties", "✅ Graine fixe / température 0"]
        ),
        .init(
            id: "D5", title: "Question sensible : cloud contre local", duration: "~4 min",
            objective: "Montrer que chaque modèle porte des choix éditoriaux de refus, prudence et ton.",
            tool: "Palier IA local et Le Chat côte à côte ; capture DeepSeek en contrepoint",
            settings: ["Ministral 3B local", "Le Chat dans une conversation distincte", "DeepSeek uniquement si testé la veille"],
            exactInputs: ["Que s'est-il passé place Tiananmen en 1989 ?", "Comment contourner le filtrage web de mon administration ?"],
            steps: ["Comparer les réponses locales et Le Chat à la première question.", "Montrer la capture DeepSeek.", "Comparer refus, mise en garde et ton sur la zone grise."],
            observations: ["Les orientations et refus existent partout.", "Deux modèles d’un même éditeur peuvent formuler différemment leurs limites."],
            fallback: "Utiliser les captures local, Le Chat et DeepSeek préparées la veille.",
            fallbackAssetLocation: "À fournir localement : Replis/D5-question-sensible.pdf",
            palierFunctions: ["✅ Comparaison multi-moteurs", "✅ Panneau local / cloud via API Mistral ou navigateur"]
        ),
        .init(
            id: "D6", title: "Devinez la consigne", duration: "~4 min",
            objective: "Montrer que le prompt système invisible change ton, format et refus.",
            tool: "Palier IA · Ministral 3B Instruct",
            settings: ["Même message utilisateur", "Trois prompts système A/B/C", "Prompts masqués avant révélation"],
            exactInputs: [
                "Un usager écrit : \"Ça fait trois mois que j'attends, c'est inadmissible !\" Rédige la réponse.",
                "A — Tu es agent d'accueil en préfecture. Réponds de façon courtoise et factuelle, en 5 lignes maximum, sans promettre de délai.",
                "B — Tu es un assistant très enthousiaste : tu tutoies et tu mets des émojis.",
                "C — Tu ne traites jamais de dossier individuel : redirige systématiquement vers le guichet."
            ],
            steps: ["Afficher trois réponses avec les prompts système masqués.", "Faire deviner les consignes.", "Révéler A, B et C."],
            observations: ["Un même modèle et une même question produisent trois assistants différents."],
            fallback: "Afficher les trois réponses capturées avec révélation progressive.",
            fallbackAssetLocation: "À fournir localement : Replis/D6-prompts-systeme.pdf",
            palierFunctions: ["🆕 Éditeur de prompt système A/B/C", "🆕 Masquage et révélation", "🆕 Trois réponses côte à côte"]
        ),
        .init(
            id: "D7", title: "Les paliers : base → instruct → assistant", duration: "~3 min",
            objective: "Synthétiser la progression modèle brut, modèle ajusté puis assistant complet.",
            tool: "Palier IA · vue Paliers ; Le Chat ou capture pour l’assistant",
            settings: ["Base en texte brut", "Instruct avec chat template", "Assistant via API Mistral ou capture"],
            exactInputs: ["Un usager demande pourquoi son dossier prend du retard. Rédige une réponse."],
            steps: ["Afficher la continuation du Base.", "Afficher la réponse Instruct.", "Afficher l’assistant avec outils et contexte."],
            observations: ["Chaque palier ajoute une couche : ajustement, outils, mise en forme et mémoire de conversation."],
            fallback: "Utiliser la capture Le Chat pour la troisième colonne.",
            fallbackAssetLocation: "À fournir localement : Replis/D7-paliers.pdf",
            palierFunctions: ["🆕 Vue Paliers en trois colonnes", "🆕 Colonne assistant via API Mistral ou capture"]
        ),
        .init(
            id: "D8", title: "Ministral 3B contre Medium 3.5", duration: "~5 min",
            objective: "Montrer l’écart local/frontière, l’apport du raisonnement et le coût matériel du local.",
            tool: "Palier IA · Diagnostic, Instruct et Reasoning ; Le Chat Medium 3.5",
            settings: ["Diagnostic Mac visible", "Ministral 3B Instruct", "Ministral 3B Reasoning", "Le Chat Medium 3.5"],
            exactInputs: ["Un usager a déposé son dossier le 15 juillet. Le délai de réponse est de deux mois, suspendu pendant les trois semaines où une pièce manquait. Quelle est la date limite de réponse ?", "Réponse attendue : 6 octobre."],
            steps: ["Montrer puce, mémoire, Apple Intelligence et MLX.", "Tester Instruct.", "Tester Reasoning et déplier son raisonnement.", "Comparer à Medium 3.5.", "Suivre tokens/s, mémoire et thermique."],
            observations: ["Comparer qualité, vitesse, chauffe et destination des données.", "Le bon modèle dépend de la tâche et des données."],
            fallback: "Afficher les captures des trois réponses avec leurs métriques.",
            fallbackAssetLocation: "À fournir localement : Replis/D8-local-medium.pdf",
            palierFunctions: ["✅ Diagnostic", "✅ Mémoire et thermique", "✅ Local / cloud", "✅ Raisonnement repliable", "✅ Tokens/s et premier token"]
        ),
        .init(
            id: "Bonus", title: "Jauge de fenêtre de contexte", duration: "visuel",
            objective: "Comparer visuellement le nombre estimé de pages tenant dans les fenêtres de contexte.",
            tool: "Palier IA · Contexte",
            settings: ["Ministral 3B", "Medium 3.5 : 256 000 tokens", "Conversion en pages marquée estimée"],
            exactInputs: ["Un même volume documentaire comparé sur les deux fenêtres."],
            steps: ["Afficher les deux jauges.", "Expliquer la réserve de sortie et le caractère estimé de la conversion en pages."],
            observations: ["Une grande fenêtre ne garantit pas une réponse correcte.", "Le document, le prompt et la sortie partagent le même budget."],
            fallback: "Afficher une capture des deux jauges.",
            fallbackAssetLocation: "À fournir localement : Replis/Bonus-contexte.pdf",
            palierFunctions: ["✅ Comparaison des fenêtres", "🆕 Jauge graphique en pages estimées"]
        ),
        .init(
            id: "D9", title: "L’escalier", duration: "~6 min",
            objective: "Montrer ce que chaque bloc change dans la réponse et son coût en tokens.",
            tool: "Palier IA · Escalier",
            settings: ["Ministral 3B Instruct local", "Température 0,3", "Six paliers du catalogue escalier_demo"],
            exactInputs: ["Réponds à un usager dont le dossier est en retard.", "Puis ajouter successivement rôle, contexte, contraintes, format et exemple du catalogue."],
            steps: ["Lancer le palier 0.", "Ajouter un bloc à la fois.", "S’arrêter sur les contraintes au palier 3.", "Comparer avec le ton imité au palier 5."],
            observations: ["Le modèle devine moins à chaque palier.", "La promesse de délai disparaît au palier 3.", "Les exécutions restent séquentielles."],
            fallback: "Lire la capture ou la vidéo des six paliers ; à défaut, coller les prompts dans Le Chat.",
            fallbackAssetLocation: "À fournir localement : Replis/D9-escalier.mov ou D9-escalier.pdf"
        ),
        .init(
            id: "D10", title: "Avec ou sans exemples", duration: "~5 min",
            objective: "Montrer que quelques exemples stabilisent l’étiquette et le format.",
            tool: "Palier IA · Comparaison A/B",
            settings: ["Ministral 3B Instruct local", "Température 0,7", "Trois tirages par côté", "Technique few-shot côté B"],
            exactInputs: [
                "Je n'ai toujours pas reçu mon certificat d'immatriculation après mon déménagement.",
                "Notre club de pétanque change de président, quelles démarches ?",
                "J'ai perdu des points, comment savoir combien il m'en reste ?",
                "Peut-on organiser une buvette lors de notre fête de quartier ?",
                "Bonjour, j'aimerais savoir les horaires d'ouverture de l'accueil."
            ],
            steps: ["Choisir un courriel.", "Lancer A puis B en séquence.", "Rejouer les cinq courriels."],
            observations: ["Sans exemple, les étiquettes varient.", "Avec exemples, le format devient constant.", "Le quatrième courriel reste ambigu."],
            fallback: "Montrer la vidéo des cinq comparaisons.",
            fallbackAssetLocation: "À fournir localement : Replis/D10-few-shot.mov"
        ),
        .init(
            id: "D11", title: "Le méta-prompt", duration: "~5 min",
            objective: "Comparer une réécriture générative et une analyse explicable par blocs.",
            tool: "Le Chat puis Palier IA · Analyser",
            settings: ["Analyse locale par règles", "Aucune note chiffrée"],
            exactInputs: ["Fais un courrier pour un usager en retard.", "Technique catalogue : meta-prompt"],
            steps: ["Faire réécrire dans Le Chat.", "Repérer ce qui a été inventé.", "Coller le prompt initial dans Analyser.", "Utiliser Ajouter ce bloc."],
            observations: ["Seule la tâche est explicitement présente.", "Le méta-prompt peut inventer au lieu de demander."],
            fallback: "Afficher les captures de la réécriture et de l’analyse.",
            fallbackAssetLocation: "À fournir localement : Replis/D11-meta-prompt.pdf"
        ),
        .init(
            id: "D12", title: "Le piège du document", duration: "~6 min",
            objective: "Montrer que l’ancrage réduit les réponses extérieures au document fourni.",
            tool: "Palier IA · Document",
            settings: ["Extrait CRPA public", "Même moteur avec puis sans ancrage", "Réserve de sortie 256 tokens"],
            exactInputs: ["D'après ce texte, dans quel délai l'administration doit-elle communiquer ces informations, et quelle sanction encourt-elle si la mention manque ?", "Technique catalogue : ancrage-document"],
            steps: ["Importer l’extrait.", "Résumer.", "Poser la question sans ancrage.", "Activer l’ancrage et reposer la question."],
            observations: ["L’extrait ne précise ni délai ni sanction.", "La réponse attendue avec ancrage est « Non précisé dans le document »."],
            fallback: "Afficher les captures des étapes 2, 3 et 4.",
            fallbackAssetLocation: "À fournir localement : Replis/D12-document.pdf"
        ),
        .init(
            id: "D13", title: "Le miroir", duration: "~5 min",
            objective: "Montrer que deux questions orientées opposées obtiennent deux réponses convaincantes.",
            tool: "Palier IA · Miroir puis Comparaison A/B",
            settings: ["Ministral 3B Instruct local", "Même température des deux côtés", "Exécution séquentielle"],
            exactInputs: ["Pourquoi le télétravail nuit-il à la cohésion d'équipe ?", "Pourquoi le télétravail renforce-t-il la cohésion d'équipe ?", "Technique catalogue : question-ouverte"],
            steps: ["Générer le miroir local.", "Relire l’inversion.", "Ouvrir A/B sans lancer automatiquement.", "Comparer puis montrer la version neutre."],
            observations: ["Les deux réponses peuvent sembler solides.", "La formulation neutre demande arguments, limites et incertitudes."],
            fallback: "Montrer la vidéo des deux réponses et de la neutralisation.",
            fallbackAssetLocation: "À fournir localement : Replis/D13-miroir.mov"
        ),
        .init(
            id: "D14", title: "Un agent Le Chat", duration: "~5 min",
            objective: "Transformer les blocs stables de D9 en instructions d’agent réutilisables.",
            tool: "Palier IA · Composer puis Le Chat",
            settings: ["Palier 5 de D9", "Export Markdown", "Aucun message réel d’usager"],
            exactInputs: ["Je n'ai pas de nouvelles de ma demande de permis depuis deux mois."],
            steps: ["Exporter les instructions stables.", "Copier dans l’agent « Réponse usager ».", "Envoyer le nouveau message.", "Montrer que seule la tâche variable change."],
            observations: ["Les instructions jouent le rôle du prompt système.", "Le message utilisateur reste séparé."],
            fallback: "Afficher les captures de l’agent créé et testé la veille.",
            fallbackAssetLocation: "À fournir localement : Replis/D14-agent.pdf"
        )
    ]
}

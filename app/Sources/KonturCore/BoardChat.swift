import Foundation

/// A provider-independent handoff for clients without a connected MCP server.
/// The application prepares a string. Only the owner can copy or send it.
public enum BoardChat {
    public enum Topic: String, Sendable, CaseIterable {
        case opportunities, changes, review
    }

    /// Build a separate allowlist for a human-reviewed prompt. Never interpolate
    /// notebook notes, dashboard prose, merchant names or individual bookings.
    public static func prompt(_ notebook: Notebook, topic: Topic, english: Bool,
                              income: Bool = false, board: AgentBoard? = nil,
                              revise: Bool = false) throws -> String {
        let facts = BoardFacts(try notebook.book)
        func t(_ en: String, _ de: String) -> String { english ? en : de }
        let question: String
        switch topic {
        case .opportunities:
            question = t("Where could I spend less each month? Suggest a specific, realistic change.",
                         "Wo kann ich jeden Monat weniger ausgeben? Empfiehl eine konkrete, realistische Änderung.")
        case .changes:
            question = t("Which costs changed most? Separate recurring patterns from individual spikes.",
                         "Welche Kosten haben sich am stärksten verändert? Unterscheide Trends und einzelne Ausschläge.")
        case .review:
            question = t("Review my existing limits. Which goals did I reach and what should I try next?",
                         "Prüfe meine bisherigen Limits. Welche Ziele habe ich erreicht und was soll ich als Nächstes versuchen?")
        }
        let protected = notebook.goal.protect.map(\.id).sorted()
        let rows: [Payload] = facts.months.map { item in
            var out: Payload = [
                "month": item.month, "observed_accounts": item.observed, "closed": item.closed,
                "excluded": item.excluded,
            ]
            if item.observed > 0 {
                out["spending_minor"] = item.spending
                out["categories_minor"] = Dictionary(uniqueKeysWithValues: item.categories.map { ($0.key.id, $0.value) })
                if income { out["income_minor"] = item.income }
            }
            return out
        }
        var context: Payload = [
            "source": facts.sample ? "fictional_demo" : "owner_selected",
            "accounts": facts.accounts, "currency": facts.currency, "scale": 100,
            "months": rows, "protected": protected,
        ]
        var identifier = "short-new-id"
        var revision = BoardRequest.create
        guard topic == .review || !revise else { throw BoardError.conflict }
        if topic == .review {
            guard let board, notebook.boards.contains(board) else { throw BoardError.conflict }
            let goals = board.draft.blocks.filter { block in
                block.kind == .budget || (income && block.kind == .savings)
            }
            if revise {
                // A request to change a specific board includes the public
                // handle and revision only after an explicit selection.
                guard !board.draft.blocks.contains(where: { $0.kind == .savings && !income })
                    else { throw BoardError.wrongScope }
                identifier = board.id
                revision = board.revision
            }
            context["prior_goals"] = try goals.map { block -> Payload in
                let definition = try JSONSerialization.jsonObject(with: JSONEncoder().encode(block))
                let observations: [Payload] = facts.evaluate(block).map { point in
                    var result: Payload = ["month": point.month, "status": point.status.rawValue]
                    if let difference = point.difference { result["headroom_minor"] = difference }
                    return result
                }
                return ["definition": definition, "observations": observations]
            }
        }
        let source = try JSONSerialization.data(withJSONObject: context, options: [.sortedKeys, .withoutEscapingSlashes])
        let currency = facts.currency
        let categories = Cluster.allCases.map(\.id).joined(separator: ", ")
        let summary = t(
            "These are selected monthly totals, in minor units. No transfer, pending or review items. Coverage can be incomplete. Never treat missing data as zero. Respect protected categories. Give no payment or investment instructions.",
            "Das sind ausgewählte Monatssummen in Cent, ohne Umbuchungen, vorgemerkte oder ungeprüfte Posten. Daten können fehlen. Fehlende Werte sind keine Nullen. Beachte geschützte Kategorien. Keine Zahlungs- oder Anlageanweisungen.")
        let task = t(
            "Explain your assumptions and the size of any savings estimate. Only judge a goal from closed, fully observed months with zero excluded entries. A negative headroom means a missed goal. End with one complete JSON object in a separate JSON code block for Cumulus. Include an analysis, concrete recommendation, chart and measurable goal.",
            "Begründe Annahmen und die Höhe einer geschätzten Ersparnis. Bewerte Ziele nur bei abgeschlossenen Monaten mit allen Konten und ohne ausgeschlossene Posten. Negativer Spielraum bedeutet, dass das Ziel verfehlt wurde. Liefere am Ende ein vollständiges JSON-Objekt in einem separaten JSON-Codeblock für Cumulus. Nutze eine Analyse, eine konkrete Empfehlung, einen Verlauf und ein messbares Ziel.")
        let sample = facts.sample
            ? t("This data is fictional.", "Das sind Beispieldaten.")
            : t("This is a private selection.", "Das ist eine private Auswahl.")
        let condition = revise
            ? t("Replace the dashboard. Keep id and if_revision exactly as shown. Preserve prior goals unless I request a change.",
                "Aktualisiere das Dashboard. Übernimm id und if_revision exakt aus der Vorlage. Behalte die bisherigen Ziele bei, sofern ich keine Änderung wünsche.")
            : t("Create a new dashboard. Choose a fresh id of 1–40 lowercase ASCII letters, digits or internal hyphens. Keep if_revision set to new.",
                "Erstelle ein neues Dashboard. Wähle eine neue id aus 1–40 ASCII-Kleinbuchstaben, Ziffern oder inneren Bindestrichen. Lass if_revision auf new.")
        let measures = income ? "spending, income, margin" : "spending"
        let extra = income ? t(
            "savings + amount_minor (positive integer) + start_month for a minimum monthly surplus after expenses.",
            "savings + amount_minor (positive Ganzzahl) + start_month für einen monatlichen Mindestüberschuss nach Ausgaben.") : ""
        let rules = t(
            """
            Replace example values. Use 1–12 blocks. Plain title ≤120 UTF-8 bytes. No extra fields, names, links or code.
            note or action + text (≤1400 or ≤420 UTF-8 bytes).
            metric or trend + measure (\(measures)). Optional category only for spending. Or {"kind":"breakdown"}.
            budget + amount_minor (nonnegative integer) + start_month (YYYY-MM) + optional category for a spending ceiling.
            \(extra)
            Categories: \(categories). Respect protected categories. One goal per category. Cumulus computes actuals. Answer in English.
            """,
            """
            Ersetze Beispielwerte. Nutze 1–12 Blöcke und höchstens 120 UTF-8-Bytes für title. Keine weiteren Felder, Namen, Links oder Code.
            note oder action + text (höchstens 1400 bzw. 420 UTF-8-Bytes).
            metric oder trend + measure (\(measures)). category optional nur bei spending. Oder {"kind":"breakdown"}.
            budget + amount_minor (Ganzzahl ab 0) + start_month (YYYY-MM) + optional category für ein Ausgabenlimit.
            \(extra)
            Kategorien: \(categories). Keine Limits für geschützte Kategorien. Ein Ziel pro Kategorie. Cumulus berechnet die Istwerte. Antworte auf Deutsch.
            """)
        return """
        \(question) \(sample) \(summary)
        \(String(decoding: source, as: UTF8.self))

        \(task)
        \(condition)
        {"id":"\(identifier)","if_revision":"\(revision)","currency":"\(currency)","title":"\(t("Short title", "Kurzer Titel"))","blocks":[{"kind":"note","text":"\(t("Analysis", "Analyse"))"},{"kind":"trend","measure":"spending"},{"kind":"action","text":"\(t("Next step", "Nächster Schritt"))"},{"kind":"budget","category":"groceries","amount_minor":25000,"start_month":"YYYY-MM"}]}
        \(rules)
        """
    }
}

extension BoardRequest {
    /// A single plain JSON document or one exact fenced JSON block. Do not
    /// try to repair or execute a fragment embedded in arbitrary chat text.
    public static func fromChat(_ input: String) throws -> Self {
        guard input.utf8.count <= byteLimit + 64 else { throw BoardError.invalid }
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\r\n", with: "\n")
        if s.hasPrefix("```") {
            guard let end = s.firstIndex(of: "\n"), ["```", "```json"].contains(String(s[..<end]).lowercased()),
                  s.hasSuffix("\n```") else { throw BoardError.invalid }
            s = String(s[s.index(after: end)...].dropLast(4))
        }
        return try Self(data: Data(s.utf8))
    }
}

public enum BoardChange: Sendable {
    case save(BoardRequest), undo(AgentBoard), remove(AgentBoard)

    public func applying(to base: Notebook) throws -> Notebook {
        var next = base
        switch self {
        case .save(let request): try next.publish(request)
        case .undo(let board): try next.undoBoard(board)
        case .remove(let board): try next.removeBoard(board)
        }
        return next
    }
}

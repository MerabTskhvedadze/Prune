import Foundation

/// Curated deterministic Tier 1 rules targeting conversational bloat, hedging,
/// polite wrappers, and verbose framing — always producing standard telegraphic English
/// without vowel-dropping or invented shorthand.
public enum DefaultRules {

    public static let all: [LintRule] = [
        // MARK: - Conversational Greetings & Closers (Politeness)
        rule(
            "polite.greeting_lead",
            .politeness,
            #"(?m)^[ \t]*(?:hi|hey|hello|good\s+(?:morning|afternoon|evening))(?:\s+(?:there|claude|chatgpt|gpt|gemini|assistant|ai|copilot|bot))?[!,.:\s]+"#,
            ""
        ),
        rule(
            "polite.sorry_to_bother",
            .politeness,
            #"(?m)^[ \t]*(?:sorry\s+to\s+bother\s+you(?:,?\s+but)?|hope\s+you(?:'re|\s+are)\s+doing\s+well[.,!\s]+)\s*"#,
            ""
        ),
        rule(
            "polite.thanks_closer",
            .politeness,
            #"(?:,\s*|\s+)\b(?:thanks?(?:\s+(?:so\s+much|a\s+lot|in\s+advance|very\s+much))?|thank\s+you(?:\s+(?:so\s+much|very\s+much|in\s+advance))?|i\s+really\s+appreciate\s+(?:it|your\s+help)|much\s+appreciated)[.!\s]*$"#,
            ""
        ),
        rule(
            "polite.if_you_dont_mind",
            .politeness,
            #"\b(?:if\s+you\s+don't\s+mind|whenever\s+you\s+have\s+a\s+(?:chance|moment|sec(?:ond)?)|if\s+it's\s+not\s+too\s+much\s+trouble),?\s*"#,
            ""
        ),

        // MARK: - Polite Request Openers (Politeness)
        rule(
            "polite.wondering_if_you_could",
            .politeness,
            #"\bi\s+(?:was\s+just\s+|was\s+|am\s+)?wondering\s+if\s+you\s+(?:could|would|can|might)(?:\s+(?:please|possibly|kindly|maybe))?\s+(?:help\s+me\s+(?:to\s+)?)?"#,
            "",
            stripsQuestionWrapper: true
        ),
        rule(
            "polite.would_appreciate_if",
            .politeness,
            #"\bi\s+(?:would|'d)\s+(?:really\s+)?appreciate\s+(?:it\s+)?if\s+you\s+(?:could|would)(?:\s+please)?\s+(?:help\s+me\s+(?:to\s+)?)?"#,
            "",
            stripsQuestionWrapper: true
        ),
        rule(
            "polite.would_you_mind",
            .politeness,
            #"\bwould\s+you\s+mind(?:\s+if\s+you)?\s+(?:please\s+)?(?:helping\s+me\s+(?:to\s+)?)?"#,
            "",
            stripsQuestionWrapper: true
        ),
        rule(
            "polite.could_can_you_please",
            .politeness,
            #"(?m)(^|[.!?]\s+)(?:please\s+)?(?:could|can|would)\s+you(?:\s+(?:please|possibly|kindly|maybe|be\s+able\s+to))?\s+(?:please\s+)?(?:help\s+me\s+(?:to\s+)?)?"#,
            "$1",
            stripsQuestionWrapper: true
        ),
        rule(
            "polite.could_you_inline_please",
            .politeness,
            #"\b(?:could|can|would)\s+you\s+(?:please|possibly|kindly)\s+"#,
            "",
            stripsQuestionWrapper: true
        ),
        rule(
            "polite.leading_please",
            .politeness,
            #"(?m)^[ \t]*please,?\s+(?!note\b)"#,
            ""
        ),
        rule(
            "polite.trailing_please",
            .politeness,
            #",?\s*\bplease(?=[.!?]?\s*$)"#,
            ""
        ),

        // MARK: - Verbose Task Framing -> Dense Imperative
        rule(
            "framing.want_to_build_app_has",
            .verboseFraming,
            #"\bi\s+(?:want|would\s+like|'d\s+like|need)\s+to\s+(?:build|create|make)\s+an?\s+(?:application|app)\s+that\s+has\b"#,
            "Build app with:"
        ),
        rule(
            "framing.want_to_build_app_tracks",
            .verboseFraming,
            #"\bi\s+(?:want|would\s+like|'d\s+like|need)\s+to\s+(?:build|create|make)\s+an?\s+(?:application|app)\s+that\b"#,
            "Build app that"
        ),
        rule(
            "framing.want_need_to_verb",
            .verboseFraming,
            #"(?m)^[ \t]*i\s+(?:really\s+)?(?:want|need|would\s+like|'d\s+like)\s+(?:you\s+)?to\s+(?:help\s+me\s+(?:to\s+)?)?(build|create|write|make|design|implement|refactor|fix|debug|add|update|edit|explain|review|summarize|generate|convert|optimize|migrate|list|compare|analyze|test|check)\b"#,
            "$1"
        ),
        rule(
            "framing.help_me_verb",
            .verboseFraming,
            #"(?m)^[ \t]*(?:help\s+me\s+(?:to\s+)?)(build|create|write|make|design|implement|refactor|fix|debug|add|update|explain|review|summarize|generate|convert|optimize|migrate|understand|solve|figure\s+out)\b"#,
            "$1"
        ),
        rule(
            "framing.act_as",
            .verboseFraming,
            #"\b(?:i\s+want\s+you\s+to\s+|please\s+)?act\s+as\s+(?:an?\s+)?(?:expert\s+)?([^.,;\n]{2,40}?)\s+and\s+(?:help\s+me\s+)?"#,
            "Act as $1; "
        ),
        rule(
            "framing.explain_to_me",
            .verboseFraming,
            #"\bexplain\s+to\s+me\b"#,
            "explain"
        ),
        rule(
            "framing.give_me_list_of",
            .verboseFraming,
            #"\b(?:give|provide)\s+me\s+(?:with\s+)?a\s+list\s+of\b"#,
            "List"
        ),
        rule(
            "framing.provide_me_with",
            .verboseFraming,
            #"\bprovide\s+me\s+with\b"#,
            "provide"
        ),
        rule(
            "framing.trying_to_figure_out",
            .verboseFraming,
            #"\bi(?:'m|\s+am)\s+(?:trying\s+to\s+figure\s+out|looking\s+for\s+a\s+way)\s+(?:how\s+)?to\b"#,
            "How to"
        ),
        rule(
            "framing.make_sure_that_you",
            .verboseFraming,
            #"\b(?:let's\s+)?make\s+sure\s+(?:that\s+)?(?:you|we)\b"#,
            "Ensure"
        ),
        rule(
            "framing.step_by_step_how_to",
            .verboseFraming,
            #"\bstep[\s-]+by[\s-]+step\s+instructions\s+(?:on\s+how\s+)?to\b"#,
            "steps to"
        ),
        rule(
            "framing.want_to_know_if",
            .verboseFraming,
            #"\bi\s+(?:just\s+)?want(?:ed)?\s+to\s+(?:know|ask)\s+(?:if|whether)\b"#,
            "Check if"
        ),

        // MARK: - Hedging & Softeners
        rule(
            "hedging.i_think_maybe",
            .hedging,
            #"\bi\s+(?:think|guess|feel\s+like)\s+(?:that\s+)?(?:maybe|perhaps|probably)\b,?\s*"#,
            ""
        ),
        rule(
            "hedging.just_wanted_to",
            .hedging,
            #"\bi\s+just\s+wanted\s+to\s+"#,
            ""
        ),
        rule(
            "hedging.kind_sort_of",
            .hedging,
            #"(?<!\b(?:a|an|the|what|which|this|that|any|some|every|each|same|one|no)\s)\b(?:kind\s+of|sort\s+of)\s+"#,
            ""
        ),
        rule(
            "hedging.conversational_adverbs",
            .hedging,
            #"\b(?:basically|actually|literally|honestly|frankly),?\s+"#,
            ""
        ),
        rule(
            "hedging.discourse_fillers",
            .hedging,
            #"(?:,\s*)?\b(?:if\s+that\s+makes\s+sense|to\s+be\s+(?:completely\s+)?honest|in\s+my\s+opinion|at\s+the\s+end\s+of\s+the\s+day|for\s+the\s+most\s+part|as\s+a\s+matter\s+of\s+fact|just\s+to\s+be\s+clear)\b,?"#,
            ""
        ),
        rule(
            "hedging.soft_just",
            .hedging,
            #"(?m)^[ \t]*just\s+(build|create|write|make|fix|debug|explain|list|show|give|return|use|add|remove|update|refactor|summarize)\b"#,
            "$1"
        ),

        // MARK: - Wordy Connectors & Redundant Constructions (Filler / Redundancy)
        rule("filler.in_order_to", .filler, #"\bin\s+order\s+to\b"#, "to"),
        rule("filler.due_to_the_fact_that", .filler, #"\b(?:due|owing)\s+to\s+the\s+fact\s+that\b"#, "because"),
        rule("filler.because_of_the_fact_that", .filler, #"\bbecause\s+of\s+the\s+fact\s+that\b"#, "because"),
        rule("filler.for_the_reason_that", .filler, #"\bfor\s+the\s+reason\s+that\b"#, "because"),
        rule("filler.in_the_event_that", .filler, #"\bin\s+the\s+event\s+that\b"#, "if"),
        rule("filler.at_this_point_in_time", .filler, #"\bat\s+(?:this\s+point|the\s+present)\s+(?:in\s+)?time\b"#, "now"),
        rule("filler.is_able_to", .filler, #"\b(?:is|are)\s+able\s+to\b"#, "can"),
        rule("filler.has_the_ability_to", .filler, #"\b(?:has|have)\s+the\s+ability\s+to\b"#, "can"),
        rule("filler.large_number_of", .filler, #"\ba\s+large\s+number\s+of\b"#, "many"),
        rule("filler.small_number_of", .filler, #"\ba\s+small\s+number\s+of\b"#, "few"),
        rule("filler.vast_majority_of", .filler, #"\bthe\s+vast\s+majority\s+of\b"#, "most"),
        rule("filler.for_the_purpose_of", .filler, #"\bfor\s+the\s+purpose\s+of\b"#, "for"),
        rule("filler.with_respect_to", .filler, #"\b(?:with\s+(?:respect|regard)\s+to|in\s+regards?\s+to)\b"#, "regarding"),
        rule("filler.important_to_note", .filler, #"\b(?:it\s+is\s+important\s+to\s+note|please\s+note|keep\s+in\s+mind)\s+that\b"#, "Note:"),
        rule("filler.take_into_consideration", .filler, #"\btake\s+into\s+consideration\b"#, "consider"),
        rule("filler.make_use_of", .filler, #"\bmake\s+use\s+of\b"#, "use"),
        rule("filler.utilize", .filler, #"\butilize\b"#, "use"),

        rule("redundancy.an_application", .redundancy, #"\ban\s+application\b"#, "app"),
        rule("redundancy.an_app", .redundancy, #"\b(build|create|make)\s+an\s+app\b"#, "$1 app"),
        rule("redundancy.whether_or_not", .redundancy, #"\bwhether\s+or\s+not\b"#, "whether"),
        rule("redundancy.each_and_every", .redundancy, #"\beach\s+and\s+every\b"#, "every"),
        rule("redundancy.first_and_foremost", .redundancy, #"\bfirst\s+and\s+foremost\b"#, "first"),
        rule("redundancy.as_adj_as_possible", .redundancy, #"\bas\s+(concise|short|simple|fast|clean|brief)\s+as\s+possible\b"#, "$1"),
        rule("redundancy.very_really_modifier", .redundancy, #"\b(?:really|very|super)\s+(concise|short|simple|fast|clean|clear|important|specific|helpful)\b"#, "$1"),
    ]

    private static func rule(
        _ id: String,
        _ category: RuleCategory,
        _ pattern: String,
        _ replacement: String,
        stripsQuestionWrapper: Bool = false
    ) -> LintRule {
        guard let compiled = LintRule(
            id: id,
            category: category,
            pattern: pattern,
            replacement: replacement,
            stripsQuestionWrapper: stripsQuestionWrapper
        ) else {
            preconditionFailure("Invalid built-in Prune LintRule regex for \(id): \(pattern)")
        }
        return compiled
    }
}

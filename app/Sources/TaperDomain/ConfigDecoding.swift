import Foundation

extension TaperConfig {
    /// Lenient decode for a hand-edited `config.json`.
    ///
    /// Synthesized `Decodable` ignores property defaults, so a file missing ANY key
    /// (an older schema, or a user who only wrote `"apps"`) would fail to decode.
    /// We overlay the user's JSON on the encoded defaults instead, so every
    /// missing key keeps its default and unknown keys are ignored.
    /// Throws only when the file is not a JSON object or a value has the wrong type.
    public static func decode(from data: Data) throws -> TaperConfig {
        guard let user = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "config.json root must be an object"))
        }
        let defaults = try JSONSerialization.jsonObject(with: JSONEncoder().encode(TaperConfig())) as! [String: Any]
        let merged = deepMerge(defaults, user)
        return try JSONDecoder().decode(TaperConfig.self, from: JSONSerialization.data(withJSONObject: merged))
    }

    private static func deepMerge(_ base: [String: Any], _ over: [String: Any]) -> [String: Any] {
        var out = base
        for (key, value) in over {
            if let b = base[key] as? [String: Any], let o = value as? [String: Any] {
                out[key] = deepMerge(b, o)
            } else {
                out[key] = value
            }
        }
        return out
    }
}

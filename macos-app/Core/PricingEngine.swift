import Foundation

public struct ModelRates: Sendable {
    public let inputPerMillion: Double
    public let outputPerMillion: Double
    public let cacheReadPerMillion: Double
    public let cacheWrite5mPerMillion: Double
    public let cacheWrite1hPerMillion: Double
    public let longContextThreshold: Int64?
    public let longContextInputMultiplier: Double
    public let longContextOutputMultiplier: Double

    public init(
        inputPerMillion: Double,
        outputPerMillion: Double,
        cacheReadPerMillion: Double,
        cacheWrite5mPerMillion: Double? = nil,
        cacheWrite1hPerMillion: Double? = nil,
        longContextThreshold: Int64? = nil,
        longContextInputMultiplier: Double = 1.0,
        longContextOutputMultiplier: Double = 1.0
    ) {
        self.inputPerMillion = inputPerMillion
        self.outputPerMillion = outputPerMillion
        self.cacheReadPerMillion = cacheReadPerMillion
        self.cacheWrite5mPerMillion = cacheWrite5mPerMillion ?? (inputPerMillion * 1.25)
        self.cacheWrite1hPerMillion = cacheWrite1hPerMillion ?? (inputPerMillion * 2.0)
        self.longContextThreshold = longContextThreshold
        self.longContextInputMultiplier = longContextInputMultiplier
        self.longContextOutputMultiplier = longContextOutputMultiplier
    }
}

public enum PricingEngine {
    public static func rates(for modelName: String) -> ModelRates {
        let m = modelName.lowercased()

        // Claude family: 5m cache write = 1.25x, 1h cache write = 2.0x.
        if m.contains("claude") || m.contains("opus") || m.contains("sonnet") || m.contains("haiku") {
            if m.contains("opus") {
                let isLegacyOpus = m.contains("opus-3") || m.contains("3-opus") || m.contains("opus-4-0") || m.contains("opus-4-1") || m.contains("opus-4.0") || m.contains("opus-4.1")
                if isLegacyOpus {
                    return ModelRates(
                        inputPerMillion: 15.0,
                        outputPerMillion: 75.0,
                        cacheReadPerMillion: 1.5,
                        cacheWrite5mPerMillion: 18.75,
                        cacheWrite1hPerMillion: 30.0,
                        longContextThreshold: 200_000,
                        longContextInputMultiplier: 2.0,
                        longContextOutputMultiplier: 1.5
                    )
                }
                // Opus 4.5 / 4.6 / 4.8 / 5 / 5.5 standard rate ($5/$25, 1M context included)
                return ModelRates(
                    inputPerMillion: 5.0,
                    outputPerMillion: 25.0,
                    cacheReadPerMillion: 0.5,
                    cacheWrite5mPerMillion: 6.25,
                    cacheWrite1hPerMillion: 10.0
                )
            }
            if m.contains("haiku") {
                return ModelRates(
                    inputPerMillion: 1.0,
                    outputPerMillion: 5.0,
                    cacheReadPerMillion: 0.1,
                    cacheWrite5mPerMillion: 1.25,
                    cacheWrite1hPerMillion: 2.0,
                    longContextThreshold: 200_000,
                    longContextInputMultiplier: 2.0,
                    longContextOutputMultiplier: 1.5
                )
            }
            return ModelRates(
                inputPerMillion: 3.0,
                outputPerMillion: 15.0,
                cacheReadPerMillion: 0.3,
                cacheWrite5mPerMillion: 3.75,
                cacheWrite1hPerMillion: 6.0,
                longContextThreshold: 200_000,
                longContextInputMultiplier: 2.0,
                longContextOutputMultiplier: 1.5
            )
        }

        // OpenAI Codex / GPT family
        if m.contains("gpt") || m.contains("codex") || m.hasPrefix("o3") || m.hasPrefix("o4") {
            if m.contains("mini") || m.contains("nano") {
                return ModelRates(
                    inputPerMillion: 0.4,
                    outputPerMillion: 1.6,
                    cacheReadPerMillion: 0.1,
                    cacheWrite5mPerMillion: 0.4,
                    cacheWrite1hPerMillion: 0.4
                )
            }
            // High-tier Astra / Pro models ($5 / $25, cached read $0.50)
            if m.contains("astra") || m.contains("-pro") {
                return ModelRates(
                    inputPerMillion: 5.0,
                    outputPerMillion: 25.0,
                    cacheReadPerMillion: 0.5,
                    cacheWrite5mPerMillion: 5.0,
                    cacheWrite1hPerMillion: 5.0
                )
            }
            // Standard Codex / Sol / GPT-5/6 tier ($1.25 / $10, cached read $0.125)
            return ModelRates(
                inputPerMillion: 1.25,
                outputPerMillion: 10.0,
                cacheReadPerMillion: 0.125,
                cacheWrite5mPerMillion: 1.25,
                cacheWrite1hPerMillion: 1.25
            )
        }

        // Gemini family
        if m.contains("gemini") {
            if m.contains("flash") || m.contains("lite") {
                return ModelRates(
                    inputPerMillion: 0.3,
                    outputPerMillion: 2.5,
                    cacheReadPerMillion: 0.03,
                    cacheWrite5mPerMillion: 0.3,
                    cacheWrite1hPerMillion: 0.3
                )
            }
            return ModelRates(
                inputPerMillion: 1.25,
                outputPerMillion: 10.0,
                cacheReadPerMillion: 0.3125,
                cacheWrite5mPerMillion: 1.25,
                cacheWrite1hPerMillion: 1.25,
                longContextThreshold: 200_000,
                longContextInputMultiplier: 2.0,
                longContextOutputMultiplier: 1.5
            )
        }

        // Fallback conservative rate for unrecognized models
        return ModelRates(
            inputPerMillion: 1.0,
            outputPerMillion: 4.0,
            cacheReadPerMillion: 0.1,
            cacheWrite5mPerMillion: 1.0,
            cacheWrite1hPerMillion: 1.0
        )
    }

    public static func estimateCostUsd(
        model: String,
        netInput: Int64,
        cachedRead: Int64,
        cacheWrite5m: Int64,
        cacheWrite1h: Int64,
        totalOutput: Int64
    ) -> Double {
        let r = rates(for: model)
        let totalContext = max(0, netInput) + max(0, cachedRead) + max(0, cacheWrite5m) + max(0, cacheWrite1h)
        let isLong = r.longContextThreshold.map { totalContext > $0 } ?? false
        let inMult = isLong ? r.longContextInputMultiplier : 1.0
        let outMult = isLong ? r.longContextOutputMultiplier : 1.0

        let inputCost = Double(max(0, netInput)) * r.inputPerMillion * inMult / 1_000_000.0
        let cacheReadCost = Double(max(0, cachedRead)) * r.cacheReadPerMillion * inMult / 1_000_000.0
        let cw5mCost = Double(max(0, cacheWrite5m)) * r.cacheWrite5mPerMillion * inMult / 1_000_000.0
        let cw1hCost = Double(max(0, cacheWrite1h)) * r.cacheWrite1hPerMillion * inMult / 1_000_000.0
        let outputCost = Double(max(0, totalOutput)) * r.outputPerMillion * outMult / 1_000_000.0
        return inputCost + cacheReadCost + cw5mCost + cw1hCost + outputCost
    }
}

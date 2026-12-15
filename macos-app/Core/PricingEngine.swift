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

        // Claude family: 5m cache write = 1.25x, 1h cache write = 2.0x, >200k context triggers 2x input / 1.5x output.
        if m.contains("claude") || m.contains("opus") || m.contains("sonnet") || m.contains("haiku") {
            if m.contains("opus") {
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
            return ModelRates(
                inputPerMillion: 2.5,
                outputPerMillion: 15.0,
                cacheReadPerMillion: 0.25,
                cacheWrite5mPerMillion: 2.5,
                cacheWrite1hPerMillion: 2.5,
                longContextThreshold: 272_000,
                longContextInputMultiplier: 2.0,
                longContextOutputMultiplier: 1.5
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

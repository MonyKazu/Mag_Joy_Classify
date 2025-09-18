import Foundation
import CoreML

/// モデルを動的にロードして (x,y,z) → 予測ラベル/確率 を返す
final class MagnetLiveClassifier {
    private let model: MLModel
    private let inputNames: [String: MLFeatureType]
    private let predictedFeatureName: String?
    private let predictedProbabilitiesName: String?

    struct Output {
        let label: String
        let probabilities: [String: Double]
    }

    init?() {
        // モデルを検索
        guard let url = Bundle.main.url(forResource: "magClassifyhome", withExtension: "mlmodelc") else {
            return nil
        }
        do {
            self.model = try MLModel(contentsOf: url)
            let desc = model.modelDescription
            self.inputNames = desc.inputDescriptionsByName.mapValues { $0.type }
            self.predictedFeatureName = desc.predictedFeatureName
            self.predictedProbabilitiesName = desc.predictedProbabilitiesName
        } catch {
            return nil
        }
    }

    /// 単一サンプル (x,y,z) を与えて推論開始
    func predict(x: Double, y: Double, z: Double) -> Output? {
        let provider: MLFeatureProvider

        // 1入力=MultiArray(3) の場合
        if inputNames.count == 1, let (name, type) = inputNames.first, case .multiArray = type {
            guard let arr = try? MLMultiArray(shape: [3], dataType: .double) else { return nil }
            arr[0] = NSNumber(value: x)
            arr[1] = NSNumber(value: y)
            arr[2] = NSNumber(value: z)
            guard let prov = try? MLDictionaryFeatureProvider(dictionary: [name: arr]) else { return nil }
            provider = prov
        } else {
            // 3スカラ入力の名前推測（よくある名前を試す）
            let candidates = [
                ["x","y","z"], ["X","Y","Z"],
                ["mag_x","mag_y","mag_z"],
                ["input_x","input_y","input_z"]
            ]
            var dict: [String: Any] = [:]
            var matched = false
            for keys in candidates {
                if inputNames.keys.contains(keys[0]) && inputNames.keys.contains(keys[1]) && inputNames.keys.contains(keys[2]) {
                    dict[keys[0]] = x; dict[keys[1]] = y; dict[keys[2]] = z
                    matched = true
                    break
                }
            }
            // 最終手段: 入力がちょうど3つならアルファベット順に割当
            if !matched && inputNames.count == 3 {
                let names = inputNames.keys.sorted()
                dict[names[0]] = x; dict[names[1]] = y; dict[names[2]] = z
                matched = true
            }
            guard matched, let prov = try? MLDictionaryFeatureProvider(dictionary: dict) else { return nil }
            provider = prov
        }

        guard let out = try? model.prediction(from: provider) else { return nil }

        // 予測ラベル
        var label = "-"
        if let name = predictedFeatureName,
           let fv = out.featureValue(for: name)?.stringValue {
            label = fv
        } else if let fv = out.featureValue(for: "classLabel")?.stringValue {
            label = fv
        }

        // 確率辞書
        var probs: [String: Double] = [:]
        if let name = predictedProbabilitiesName,
           let dict = out.featureValue(for: name)?.dictionaryValue as? [String: NSNumber] {
            probs = dict.mapValues { $0.doubleValue }
        } else if let dict = out.featureValue(for: "classLabelProbs")?.dictionaryValue as? [String: NSNumber] {
            probs = dict.mapValues { $0.doubleValue }
        }

        return Output(label: label, probabilities: probs)
    }
}

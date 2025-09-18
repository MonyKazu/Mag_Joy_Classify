import SwiftUI
import CoreMotion
import CoreML

private let INFER_HOST = "172.16.0.27" // ←PCのローカルIPに
private let INFER_PORT: UInt16 = 12346  // 生データと別ポートを推奨

class MagnetometerManager: ObservableObject {
    private let motionManager = CMMotionManager()
    
    // MARK: - 公開プロパティ（UI更新用）
    @Published var magneticData: [MagneticDataPoint] = []
    @Published var statusMessage = "準備完了"
    @Published var isCalibrating = false
    @Published var isMeasuring = false
    @Published var isCalibrated = false
    @Published var currentX: Double = 0.0
    @Published var currentY: Double = 0.0
    @Published var currentZ: Double = 0.0
    // 推論テレメトリ送信
    private let inferenceTx = InferenceTelemetry(host: INFER_HOST, port: INFER_PORT)

    
    // MARK: - 地磁気ベースライン保存用
    private var baselineX: Double = 0.0
    private var baselineY: Double = 0.0
    private var baselineZ: Double = 0.0
    
    // MARK: - キャリブレーション用の一時保存配列
    private var calibrationDataX: [Double] = []
    private var calibrationDataY: [Double] = []
    private var calibrationDataZ: [Double] = []
    
    // グラフ表示用のデータポイント最大数（メモリ管理）
    private let maxDataPoints = 100
    
    // === 追加: 分類器 ===
    private let classifier = MagnetLiveClassifier()
    private let inferQueue = DispatchQueue(label: "ml.infer.queue")
    private var lastInferTime = Date.distantPast
    private let inferInterval: TimeInterval = 0.05  // 20Hz 相当
    
    @Published var predictedLabel: String = "-"
    @Published var predictedTopProbs: [(String, Double)] = []
    
    init() { setupMagnetometer() }
    
    private func setupMagnetometer() {
        if !motionManager.isMagnetometerAvailable {
            statusMessage = "磁力計が利用できません"
        }
        motionManager.magnetometerUpdateInterval = 0.01  // 100Hz
    }
    
    // MARK: - 地磁気ベースライン取得（5秒）
    func startCalibration() {
        isCalibrating = true
        statusMessage = "地磁気ベースライン取得中..."
        calibrationDataX.removeAll()
        calibrationDataY.removeAll()
        calibrationDataZ.removeAll()
        
        motionManager.startMagnetometerUpdates(to: .main) { [weak self] (data, _) in
            guard let self = self, let m = data?.magneticField else { return }
            self.calibrationDataX.append(m.x)
            self.calibrationDataY.append(m.y)
            self.calibrationDataZ.append(m.z)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { [weak self] in
            self?.completeCalibration()
        }
    }
    
    private func completeCalibration() {
        motionManager.stopMagnetometerUpdates()
        if !calibrationDataX.isEmpty {
            baselineX = calibrationDataX.reduce(0, +) / Double(calibrationDataX.count)
            baselineY = calibrationDataY.reduce(0, +) / Double(calibrationDataY.count)
            baselineZ = calibrationDataZ.reduce(0, +) / Double(calibrationDataZ.count)
            isCalibrated = true
            statusMessage = String(format: "ベースライン設定完了 (X:%.2f, Y:%.2f, Z:%.2f)",
                                   baselineX, baselineY, baselineZ)
        } else {
            statusMessage = "キャリブレーション失敗"
        }
        isCalibrating = false
    }
    
    // MARK: - 測定開始（生→補正→UI/グラフ）＋推論
    func startMeasurement() {
        guard isCalibrated else {
            statusMessage = "先に地磁気ベースラインを取得してください"
            return
        }
        isMeasuring = true
        statusMessage = "測定中..."
        magneticData.removeAll()
        
        // 推論送信を開始
        inferenceTx?.start()

        motionManager.startMagnetometerUpdates(to: .main) { [weak self] (data, _) in
            guard let self = self, let m = data?.magneticField else { return }
            
            // 補正
            let correctedX = m.x - self.baselineX
            let correctedY = m.y - self.baselineY
            let correctedZ = m.z - self.baselineZ
            
            // --- UIの現在値は毎サンプル更新（← ここが重要） ---
            self.currentX = correctedX
            self.currentY = correctedY
            self.currentZ = correctedZ
            
            // --- グラフも毎サンプル追記 ---
            let dp = MagneticDataPoint(timestamp: Date(), x: correctedX, y: correctedY, z: correctedZ)
            self.magneticData.append(dp)
            if self.magneticData.count > self.maxDataPoints {
                self.magneticData.removeFirst()
            }
            
            // --- 分類推論だけスロットル ---
            let now = Date()
            if now.timeIntervalSince(self.lastInferTime) >= self.inferInterval {
                self.lastInferTime = now
                let x = correctedX, y = correctedY, z = correctedZ
                self.inferQueue.async { [weak self] in
                    guard let self = self,
                          let out = self.classifier?.predict(x: x, y: y, z: z) else { return }
                    let top3 = out.probabilities.sorted { $0.value > $1.value }.prefix(3)
                    DispatchQueue.main.async {
                        self.predictedLabel = out.label
                        self.predictedTopProbs = Array(top3)
                        
                        // 推論結果をPCへJSON送信（1行）
                        self.inferenceTx?.sendInference(label: out.label,
                                                        probs: out.probabilities,
                                                        x: x, y: y, z: z)
                    }
                }
            }
        }
    }
    
    // MARK: - 測定停止（※ クラス直下に置く）
    func stopMeasurement() {
        motionManager.stopMagnetometerUpdates()
        isMeasuring = false
        statusMessage = "測定停止"
        
        // 推論送信も停止
        inferenceTx?.stop()
    }
    
    deinit {
        motionManager.stopMagnetometerUpdates()
    }
}

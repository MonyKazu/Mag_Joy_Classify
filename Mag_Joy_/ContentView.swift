// ContentView.swift
// メインのユーザーインターフェース

import SwiftUI

struct ContentView: View {
    @StateObject private var magnetometerManager = MagnetometerManager()
    
    var body: some View {
        VStack {
            // MARK: - ステータス表示セクション
            StatusView(statusMessage: magnetometerManager.statusMessage)
            
            // MARK: - コントロールボタンセクション
            ControlButtonsView(magnetometerManager: magnetometerManager)
            
            // MARK: - グラフ表示セクション
            MagneticChartView(magneticData: magnetometerManager.magneticData)
            
            // MARK: - 現在値表示セクション
            CurrentValuesView(
                x: magnetometerManager.currentX,
                y: magnetometerManager.currentY,
                z: magnetometerManager.currentZ
            )
            // ★ 追加: 分類結果表示
            ClassifierResultView(
                label: magnetometerManager.predictedLabel,
                topProbs: magnetometerManager.predictedTopProbs
            )
            .padding(.top, 8)
            Spacer()
        }
        .padding()
    }
}

// MARK: - ステータス表示ビュー
struct StatusView: View {
    let statusMessage: String
    
    var body: some View {
        Text(statusMessage)
            .font(.headline)
            .padding()
    }
}

// 分類結果ビュー
struct ClassifierResultView: View {
    let label: String
    let topProbs: [(String, Double)]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("分類結果").font(.title3).bold()
            HStack {
                Text("予測:").font(.headline)
                Text(label).font(.headline)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(UIColor.systemGray5))
                    .cornerRadius(6)
            }
            ForEach(Array(topProbs.enumerated()), id: \.0) { _, item in
                let (cls, p) = item
                HStack {
                    Text(cls)
                        .frame(width: 80, alignment: .leading)
                    ProgressView(value: p)
                    Text(String(format: "%.1f%%", p * 100))
                        .frame(width: 60, alignment: .trailing)
                        .monospacedDigit()
                }
            }
        }
        .padding()
        .background(Color(UIColor.systemGray6))
        .cornerRadius(12)
    }
}

// MARK: - コントロールボタンビュー
struct ControlButtonsView: View {
    @ObservedObject var magnetometerManager: MagnetometerManager
    
    var body: some View {
        VStack(spacing: 15) {
            // キャリブレーションボタン
            Button("地磁気ベースライン取得") {
                magnetometerManager.startCalibration()
            }
            .padding()
            .background(Color.blue)
            .foregroundColor(.white)
            .cornerRadius(8)
            .disabled(magnetometerManager.isCalibrating || magnetometerManager.isMeasuring)
            
            // 測定開始/停止ボタン
            Button(magnetometerManager.isMeasuring ? "測定停止" : "測定開始") {
                if magnetometerManager.isMeasuring {
                    magnetometerManager.stopMeasurement()
                } else {
                    magnetometerManager.startMeasurement()
                }
            }
            .padding()
            .background(magnetometerManager.isCalibrated ? Color.green : Color.gray)
            .foregroundColor(.white)
            .cornerRadius(8)
            .disabled(!magnetometerManager.isCalibrated || magnetometerManager.isCalibrating)
        }
    }
}

// MARK: - 現在値表示ビュー
struct CurrentValuesView: View {
    let x: Double
    let y: Double
    let z: Double
    
    var body: some View {
        VStack(alignment: .leading) {
            Text("現在の補正済み磁場値:")
                .font(.headline)
            Text("X: \(x, specifier: "%.2f") μT")
            Text("Y: \(y, specifier: "%.2f") μT")
            Text("Z: \(z, specifier: "%.2f") μT")
        }
        .padding()
    }
}

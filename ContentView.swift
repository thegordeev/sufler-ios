import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var model = TeleprompterViewModel()

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
                .ignoresSafeArea()

            TeleprompterTextView(
                text: model.scriptText,
                fontSize: model.fontSize,
                highlightedRange: model.highlightedWordRange
            )
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .scaleEffect(
                x: model.mirrorHorizontally ? -1 : 1,
                y: model.mirrorVertically ? -1 : 1
            )
            .animation(.easeInOut(duration: 0.18), value: model.mirrorHorizontally)
            .animation(.easeInOut(duration: 0.18), value: model.mirrorVertically)

            if model.scriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack {
                    Spacer()
                    Text("Откройте меню и вставьте текст суфлера.")
                        .font(.system(size: 24, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 24)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
            }

            if let statusBanner = model.statusBanner {
                StatusPill(statusBanner: statusBanner)
                    .padding(.top, 16)
                    .padding(.leading, 20)
            }

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    VStack(alignment: .trailing, spacing: 12) {
                        if model.isMenuPresented {
                            ControlPanel(model: model)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }

                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                                model.isMenuPresented.toggle()
                            }
                        } label: {
                            Image(systemName: model.isMenuPresented ? "xmark" : "slider.horizontal.3")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 58, height: 58)
                                .background(.ultraThinMaterial, in: Circle())
                                .overlay {
                                    Circle()
                                        .stroke(Color.white.opacity(0.16), lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(20)
                }
            }
        }
        .sheet(isPresented: $model.isEditorPresented) {
            EditScriptView(text: $model.scriptText)
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            model.stopTracking(keepProgress: true, keepStatusMessage: true)
        }
    }
}

private struct ControlPanel: View {
    @ObservedObject var model: TeleprompterViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelButton(title: "Редактировать текст", systemImage: "square.and.pencil") {
                model.isEditorPresented = true
                withAnimation(.easeInOut(duration: 0.18)) {
                    model.isMenuPresented = false
                }
            }

            HStack(spacing: 10) {
                PanelButton(title: "A-", systemImage: "textformat.size.smaller") {
                    model.decreaseFontSize()
                }

                PanelButton(title: "A+", systemImage: "textformat.size.larger") {
                    model.increaseFontSize()
                }
            }

            HStack(spacing: 10) {
                TogglePanelButton(
                    title: "Горизонталь",
                    systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                    isActive: model.mirrorHorizontally
                ) {
                    model.mirrorHorizontally.toggle()
                }

                TogglePanelButton(
                    title: "Вертикаль",
                    systemImage: "arrow.up.and.down.righttriangle.up.righttriangle.down",
                    isActive: model.mirrorVertically
                ) {
                    model.mirrorVertically.toggle()
                }
            }

            HStack(spacing: 10) {
                TogglePanelButton(
                    title: model.isTrackingSpeech ? "Стоп распознавание" : "Старт распознавание",
                    systemImage: model.isTrackingSpeech ? "stop.circle" : "waveform.circle",
                    isActive: model.isTrackingSpeech
                ) {
                    model.toggleTracking()
                }

                PanelButton(title: "Сброс", systemImage: "arrow.counterclockwise") {
                    model.resetTracking()
                }
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        }
        .frame(maxWidth: 360)
    }
}

private struct PanelButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private struct TogglePanelButton: View {
    let title: String
    let systemImage: String
    let isActive: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(isActive ? Color.black : .white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    Group {
                        if isActive {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.orange)
                        } else {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.white.opacity(0.09))
                        }
                    }
                )
        }
        .buttonStyle(.plain)
    }
}

private struct StatusPill: View {
    let statusBanner: TeleprompterViewModel.StatusBanner

    private var tint: Color {
        switch statusBanner.kind {
        case .live:
            return .green
        case .info:
            return .orange
        case .error:
            return .red
        }
    }

    var body: some View {
        Text(statusBanner.text)
            .font(.system(size: 15, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(tint.opacity(0.35), in: Capsule())
            .overlay {
                Capsule()
                    .stroke(tint.opacity(0.55), lineWidth: 1)
            }
    }
}

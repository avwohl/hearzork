import SwiftUI

/// Check echo and the first words after the tone.
struct AECProbeView: View {
    var voice: VoiceCoordinator
    @Environment(\.dismiss) private var dismiss
    @State private var probe: AECProbe?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("The normal test checks for echo and lost words. The open microphone test checks for echo during speech.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    GroupBox("Phrase") {
                        Text(AECProbe.phrase)
                            .font(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    if let probe {
                        verdictBadge(probe.verdict)

                        GroupBox("Recognizer heard") {
                            Text(probe.heard.isEmpty ? "—" : probe.heard)
                                .font(.body.monospaced())
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel("Recognizer heard: \(probe.heard.isEmpty ? "nothing" : probe.heard)")
                        }

                        Text(probe.status)
                            .font(.callout)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Toggle("Test with the microphone open during speech", isOn: Binding(
                            get: { probe.testOpenMic },
                            set: { probe.testOpenMic = $0 }
                        ))
                        .disabled(probe.isRunning)

                        Button {
                            probe.run()
                        } label: {
                            Label(probe.isRunning ? "Running…" : "Run test", systemImage: "waveform.badge.mic")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(probe.isRunning)
                        .accessibilityHint("Follow the spoken instructions.")
                    }
                }
                .padding()
            }
            .navigationTitle("Voice Diagnostics")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { if probe == nil { probe = AECProbe(voice: voice) } }
            .onDisappear { probe?.stop() }
        }
    }

    @ViewBuilder
    private func verdictBadge(_ verdict: AECProbe.Verdict) -> some View {
        let (text, color, icon): (String, Color, String) = {
            switch verdict {
            case .idle:          return ("Not run yet", .secondary, "circle")
            case .running:       return ("Running…", .blue, "waveform")
            case .clear:         return ("Command recognized", .green, "checkmark.circle.fill")
            case .leaked:        return ("Possible echo", .red, "exclamationmark.triangle.fill")
            case .inconclusive:  return ("Inconclusive", .orange, "questionmark.circle.fill")
            case .failed(let m): return ("Failed: \(m)", .red, "xmark.octagon.fill")
            }
        }()
        Label(text, systemImage: icon)
            .font(.headline)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Result: \(text)")
    }
}

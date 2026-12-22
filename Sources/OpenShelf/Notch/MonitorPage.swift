import SwiftUI

/// Brightness, volume and resolution.
struct MonitorPage: View {
    let monitor: MonitorModel
    let controller: NotchController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let brightness = monitor.brightness {
                slider("Osvetljenje", "sun.max", Binding(get: { brightness }, set: { monitor.setBrightness($0) }))
            } else {
                NoticeRow(text: "Osvetljenje ovog monitora ne može da se menja odavde.")
            }
            if let volume = monitor.volume {
                slider("Jačina zvuka", "speaker.wave.2", Binding(get: { volume }, set: { monitor.setVolume($0) }))
            } else {
                NoticeRow(text: "Ovaj izlaz za zvuk nema podešavanje jačine.")
            }
            HStack(spacing: 10) {
                Image(systemName: "display").frame(width: 22)
                Text("Rezolucija").frame(width: 90, alignment: .leading)
                Menu(monitor.current?.title ?? "Nepoznato") {
                    ForEach(monitor.resolutions) { resolution in
                        Button { controller.choose(resolution) } label: {
                            if resolution == monitor.current {
                                Label(resolution.title, systemImage: "checkmark")
                            } else {
                                Text(resolution.title)
                            }
                        }
                    }
                }
                .frame(maxWidth: 220)
                .accessibilityLabel("Rezolucija")
            }
            if let seconds = monitor.secondsToRevert {
                HStack(spacing: 8) {
                    Text("Vraća se za \(seconds) s.")
                    Button("Zadrži") { monitor.keepResolution() }
                    Button("Vrati odmah") { monitor.revertResolution() }
                }
                .buttonStyle(NotchButtonStyle())
                .foregroundStyle(.yellow)
            }
        }
        .font(.system(size: 13))
    }

    private func slider(_ title: String, _ symbol: String, _ value: Binding<Double>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 22)
            Text(title).frame(width: 90, alignment: .leading)
            Slider(value: value, in: 0...1)
                .accessibilityLabel(title)
            Text("\(Int((value.wrappedValue * 100).rounded()))%")
                .font(.system(size: 12).monospacedDigit())
                .frame(width: 42, alignment: .trailing)
        }
    }
}

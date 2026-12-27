import SwiftUI

struct ContentView: View {
    @StateObject private var camera = Camera()
    @Environment(\.scenePhase) private var phase
    @State private var tab = "Exposure"

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Color.black
                if let image = camera.preview {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            }
            Text(camera.message).font(.footnote).frame(height: 18)

            Picker("Panel", selection: $tab) {
                ForEach(["Exposure", "Tone", "Frame"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented)

            VStack(spacing: 8) {
                switch tab {
                case "Exposure": exposure
                case "Tone": tone
                default: frame
                }
            }.frame(height: 150, alignment: .top)

            Button(action: camera.shoot) {
                Circle().fill(.white).frame(width: 68, height: 68)
            }
            .disabled(camera.busy)
            .opacity(camera.busy ? 0.4 : 1)
            .accessibilityLabel("Take photo")
        }
        .padding(.horizontal)
        .tint(.white)
        .onAppear { camera.start() }
        .onChange(of: phase) { _, new in
            if new == .active { camera.start() }
            if new == .background { camera.stop() }
        }
    }

    @ViewBuilder private var exposure: some View {
        Toggle("Manual", isOn: $camera.manual).tint(.gray)
        if camera.manual {
            let seconds = pow(2, camera.shutter)
            row(seconds < 1 ? "1/\(Int((1 / seconds).rounded()))" : "1 s") {
                Slider(value: $camera.shutter, in: camera.shutterRange)
            }
            row("ISO \(Int(camera.iso))") { Slider(value: $camera.iso, in: camera.isoRange) }
        } else {
            row(String(format: "%+.1f EV", camera.bias)) {
                Slider(value: $camera.bias, in: -3...3)
            }
        }
    }

    @ViewBuilder private var tone: some View {
        Picker("Filter", selection: $camera.look.filter) {
            ForEach(ColorFilter.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented)
        row("Contrast") { Slider(value: $camera.look.contrast, in: 0.6...1.6) }
        row("Shadows") { Slider(value: $camera.look.shadows, in: -0.7...0.7) }
        row("Highlights") { Slider(value: $camera.look.highlights, in: 0.3...1) }
    }

    @ViewBuilder private var frame: some View {
        Picker("Crop", selection: $camera.look.crop) {
            ForEach(Crop.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).disabled(camera.hasFirst)
        Toggle("Double exposure", isOn: $camera.doubleOn).tint(.gray)
        if camera.doubleOn {
            Picker("Blend", selection: $camera.look.blend) {
                ForEach(Blend.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
        }
    }

    private func row(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(label).font(.footnote.monospacedDigit()).frame(width: 76, alignment: .leading)
            control()
        }
    }
}

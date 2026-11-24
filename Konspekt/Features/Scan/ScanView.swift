import SwiftUI

struct ScanView: View {
    var onSave: (Int) -> Void
    @StateObject private var viewModel = ScanViewModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(hex: 0x0C0D11).ignoresSafeArea()
                VStack(spacing: 18) {
                    header
                    Spacer(minLength: 5)
                    demoPage
                        .frame(maxWidth: 300, maxHeight: min(geometry.size.height * 0.53, 420))
                    Spacer(minLength: 5)
                    Text("Демо-сканер: добавьте пример страницы")
                        .font(.system(size: 14, weight: .medium)).multilineTextAlignment(.center)
                        .foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 13)
                        .frame(maxWidth: .infinity)
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.white.opacity(0.14)))
                    controls
                }.padding(.horizontal, 20).padding(.top, 15).padding(.bottom, 10)
            }
        }
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack {
            Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 46, height: 46).background(.white.opacity(0.14), in: Circle()) }
                .accessibilityLabel("Закрыть сканер")
            Spacer()
            HStack(spacing: 8) {
                Circle().fill(.green).frame(width: 7, height: 7)
                Text("Демо · страница \(viewModel.pageCount + 1)").font(.system(size: 13, weight: .bold))
            }.padding(.horizontal, 14).frame(height: 44).background(.white.opacity(0.14), in: Capsule())
            Spacer()
            Button { viewModel.flashEnabled.toggle() } label: {
                Image(systemName: viewModel.flashEnabled ? "bolt.fill" : "bolt.slash")
                    .frame(width: 46, height: 46).background(.white.opacity(0.14), in: Circle())
            }.accessibilityLabel(viewModel.flashEnabled ? "Выключить вспышку" : "Включить вспышку")
                .accessibilityHint("Демонстрационная кнопка")
        }.foregroundStyle(.white)
    }

    private var demoPage: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0xECE9DD))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppStyle.yellow, lineWidth: 3).padding(-4))
            VStack(alignment: .leading, spacing: 14) {
                pageLine(0.55, Color(hex: 0x293967), 7)
                pageLine(0.92, Color(hex: 0x9297A7), 5)
                pageLine(0.86, Color(hex: 0x9297A7), 5)
                pageLine(0.95, Color(hex: 0x9297A7), 5)
                pageLine(0.70, Color(hex: 0x9297A7), 5)
                Spacer().frame(height: 12)
                pageLine(0.52, Color(hex: 0xCBD0DF), 20)
                Spacer().frame(height: 10)
                pageLine(0.92, Color(hex: 0x9297A7), 5)
                pageLine(0.80, Color(hex: 0x9297A7), 5)
                pageLine(0.88, Color(hex: 0x9297A7), 5)
                pageLine(0.64, Color(hex: 0x9297A7), 5)
                Spacer(minLength: 0)
            }.padding(30)
        }.rotationEffect(.degrees(-2)).padding(12).accessibilityHidden(true)
    }

    private func pageLine(_ fraction: CGFloat, _ color: Color, _ height: CGFloat) -> some View {
        GeometryReader { proxy in RoundedRectangle(cornerRadius: 5).fill(color).frame(width: proxy.size.width * fraction, height: height) }.frame(height: height)
    }

    private var controls: some View {
        HStack {
            VStack(spacing: 4) {
                Image(systemName: "doc.text").font(.system(size: 23)).frame(width: 52, height: 52)
                    .foregroundStyle(AppStyle.ink).background(AppStyle.background, in: RoundedRectangle(cornerRadius: 14))
                Text("\(viewModel.pageCount) стр.").font(.caption2)
            }.frame(width: 65)
            Spacer()
            Button { viewModel.captureDemoPage() } label: {
                Circle().fill(.white).frame(width: 58, height: 58).padding(5)
                    .overlay(Circle().stroke(.white, lineWidth: 3))
            }.accessibilityLabel("Добавить пример страницы")
            Spacer()
            Button("Готово") { onSave(viewModel.pageCount) }
                .font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                .padding(.horizontal, 17).frame(height: 48).background(AppStyle.blue, in: Capsule())
                .disabled(viewModel.pageCount == 0).opacity(viewModel.pageCount == 0 ? 0.45 : 1)
        }.padding(12).background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 30))
    }
}

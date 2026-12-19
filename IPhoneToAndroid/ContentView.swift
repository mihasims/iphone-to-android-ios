import SwiftUI

struct ContentView: View {
    @StateObject private var sender = SenderViewModel()
    @AppStorage("serverAddress") private var address = "192.168.1.115:8080"
    @FocusState private var addressFocused: Bool

    private let bg = Color(red: 0.06, green: 0.09, blue: 0.16)
    private let card = Color.white.opacity(0.07)
    private let accent = Color(red: 0.05, green: 0.55, blue: 0.52)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                addressCard
                sendButton
                if sender.isSending || sender.total > 0 {
                    progressCard
                }
                statusCard
                rulesCard
            }
            .padding(16)
        }
        .background(bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onTapGesture { addressFocused = false }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("iPhone → Android")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white)
            Text("Отправка всех фото и видео на Android одним нажатием")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
        }
        .padding(.top, 8)
    }

    private var addressCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Адрес Android")
                .font(.headline)
                .foregroundStyle(.white)
            TextField("192.168.1.115:8080", text: $address)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .focused($addressFocused)
                .disabled(sender.isSending)
                .padding(12)
                .background(Color.white.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .foregroundStyle(.white)
            Text("Посмотрите на экране приложения «iPhone Sync» на Android (строка IP:порт) или отсканируйте QR-код камерой — откроется страница с этим адресом.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.6))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var sendButton: some View {
        VStack(spacing: 10) {
            Button {
                addressFocused = false
                sender.startSend(address: address)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                    Text(sender.isSending ? "Идёт отправка…" : "Отправить все фото на Android")
                        .fontWeight(.semibold)
                }
                .font(.system(size: 17, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(sender.isSending ? Color.gray.opacity(0.55) : accent)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .disabled(sender.isSending)
            if sender.isSending {
                Button("Отменить отправку") {
                    sender.cancel()
                }
                .font(.subheadline)
                .foregroundStyle(Color.red.opacity(0.9))
            }
        }
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            ProgressView(value: Double(sender.processed), total: Double(max(sender.total, 1)))
                .tint(accent)
            HStack {
                Text("Обработано: \(sender.processed) из \(sender.total)")
                Spacer()
                Text("Сохранено: \(sender.saved) • Дубликатов: \(sender.duplicates) • Ошибок: \(sender.errors)")
            }
            .font(.caption)
            .foregroundStyle(.white.opacity(0.75))
            if !sender.currentName.isEmpty {
                Text(sender.currentName)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var statusCard: some View {
        Text(sender.status)
            .font(.footnote)
            .foregroundStyle(.white.opacity(0.88))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(card)
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var rulesCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Как это работает")
                .font(.headline)
                .foregroundStyle(.white)
            Text("• На Android откройте приложение «iPhone Sync» — сервер уже работает, видны QR-код и адрес.")
            Text("• iPhone и Android должны быть в одной Wi‑Fi-сети или подключены к точке доступа Android.")
            Text("• Нажмите «Отправить все фото на Android» — уйдут все фото и видео из галереи iPhone, выделять ничего не нужно.")
            Text("• Повторная отправка безопасна: Android пропускает уже полученные файлы (дубликаты по SHA‑256).")
            Text("• Фото появятся в галерее Android (DCIM/iPhone_Sync) и в ленте приложения.")
        }
        .font(.caption)
        .foregroundStyle(.white.opacity(0.68))
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

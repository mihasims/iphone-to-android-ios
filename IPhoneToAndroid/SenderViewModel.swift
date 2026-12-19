import Foundation
import Combine
import Photos
import UIKit

struct PreparedUpload {
    let url: URL
    let name: String
    let mime: String
}

/// Отправляет ВСЕ фото и видео из галереи iPhone на Android-сервер (приложение «iPhone Sync»).
/// Сервер принимает сырые байты через POST /api/upload?name=... и сам отсеивает дубликаты по SHA-256.
@MainActor
final class SenderViewModel: ObservableObject {
    @Published var isSending = false
    @Published var status = "Готов к отправке"
    @Published var currentName = ""
    @Published var processed = 0
    @Published var total = 0
    @Published var saved = 0
    @Published var duplicates = 0
    @Published var errors = 0
    @Published var lastError = ""

    private var task: Task<Void, Never>?

    func cancel() {
        task?.cancel()
    }

    func startSend(address: String) {
        guard !isSending else { return }
        guard let endpoint = Self.parseAddress(address) else {
            status = "Неверный адрес. Пример: 192.168.1.115:8080"
            return
        }
        isSending = true
        processed = 0
        total = 0
        saved = 0
        duplicates = 0
        errors = 0
        lastError = ""
        currentName = ""
        status = "Запрос доступа к фото…"
        let host = endpoint.host
        let port = endpoint.port
        task = Task { [weak self] in
            guard let self else { return }
            await self.runSend(host: host, port: port)
        }
    }

    private func runSend(host: String, port: Int) async {
        defer { isSending = false }

        let granted = await self.requestPhotoAccess()
        guard granted else {
            status = "Нет доступа к фото. Откройте Настройки → «Фото на Android» → «Фото» → «Все фото»."
            return
        }

        // Собираем все фото и видео, сначала новые
        var assets: [PHAsset] = []
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        PHAsset.fetchAssets(with: .image, options: options).enumerateObjects { asset, _, _ in
            assets.append(asset)
        }
        PHAsset.fetchAssets(with: .video, options: options).enumerateObjects { asset, _, _ in
            assets.append(asset)
        }
        assets.sort { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }

        total = assets.count
        if total == 0 {
            status = "В галерее iPhone нет фото или видео"
            return
        }

        status = "Отправка на Android…"
        let session = Self.makeSession()
        let tmpDir = FileManager.default.temporaryDirectory

        for (index, asset) in assets.enumerated() {
            if Task.isCancelled {
                status = "Отменено: обработано \(processed) из \(total)"
                return
            }
            processed = index
            let fileName = Self.originalFileName(asset)
            currentName = fileName
            status = "Отправка \(index + 1) из \(total)…"
            var tempURL: URL?
            do {
                let prepared = try await Self.prepareFile(asset: asset, name: fileName, tmpDir: tmpDir)
                tempURL = prepared.url
                let result = try await Self.upload(
                    session: session, host: host, port: port,
                    name: prepared.name, mime: prepared.mime, fileURL: prepared.url
                )
                switch result {
                case "saved":
                    saved += 1
                case "duplicate":
                    duplicates += 1
                default:
                    errors += 1
                    lastError = "Неожиданный ответ сервера: \(result)"
                }
            } catch {
                errors += 1
                lastError = error.localizedDescription
            }
            if let tempURL {
                try? FileManager.default.removeItem(at: tempURL)
            }
            processed = index + 1
        }

        if Task.isCancelled {
            status = "Отменено: обработано \(processed) из \(total)"
        } else {
            var text = "Готово: сохранено \(saved), уже были \(duplicates)"
            if errors > 0 { text += ", ошибок \(errors)" }
            if errors > 0 && !lastError.isEmpty { text += "\n\(lastError)" }
            status = text
            currentName = ""
        }
    }

    // MARK: - Разбор адреса

    nonisolated static func parseAddress(_ raw: String) -> (host: String, port: Int)? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if s.lowercased().hasPrefix("http://") { s = String(s.dropFirst(7)) }
        if s.lowercased().hasPrefix("https://") { s = String(s.dropFirst(8)) }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        var host = s
        var port = 8080
        if let colon = s.lastIndex(of: ":") {
            let p = String(s[s.index(after: colon)...])
            if let value = Int(p), value > 0, value < 65536 {
                host = String(s[..<colon])
                port = value
            }
        }
        if host.isEmpty { return nil }
        return (host, port)
    }

    // MARK: - Доступ к медиатеке

    private func requestPhotoAccess() async -> Bool {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if current == .authorized || current == .limited { return true }
        return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { newStatus in
                cont.resume(returning: newStatus == .authorized || newStatus == .limited)
            }
        }
    }

    // MARK: - Подготовка файла

    nonisolated static func originalFileName(_ asset: PHAsset) -> String {
        if let resource = PHAssetResource.assetResources(for: asset).first {
            let n = resource.originalFilename.trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty { return n }
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let stamp = formatter.string(from: asset.creationDate ?? Date())
        return asset.mediaType == .video ? "VID_\(stamp).mov" : "IMG_\(stamp).jpg"
    }

    nonisolated static func prepareFile(asset: PHAsset, name: String, tmpDir: URL) async throws -> PreparedUpload {
        let safeName = name.replacingOccurrences(of: "/", with: "_")
        let fileURL = tmpDir.appendingPathComponent(UUID().uuidString + "_" + safeName)
        try? FileManager.default.removeItem(at: fileURL)

        if asset.mediaType == .video {
            let resources = PHAssetResource.assetResources(for: asset)
            guard let resource = resources.first(where: { $0.type == .fullSizeVideo })
                ?? resources.first(where: { $0.type == .video })
                ?? resources.first else {
                throw NSError(domain: "PhotoSender", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "Не найден видео-файл в галерее"])
            }
            let options = PHAssetResourceRequestOptions()
            options.isNetworkAccessAllowed = true
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                PHAssetResourceManager.default().writeData(for: resource, toFile: fileURL, options: options) { error in
                    if let error {
                        cont.resume(throwing: error)
                    } else {
                        cont.resume()
                    }
                }
            }
            return PreparedUpload(url: fileURL, name: name, mime: mimeType(for: name))
        }

        let data: Data? = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data?, Error>) in
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.version = .current
            options.deliveryMode = .highQualityFormat
            options.isSynchronous = false
            var finished = false
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { imageData, _, _, info in
                if finished { return }
                if let cancelled = info?[PHImageCancelledKey] as? Bool, cancelled {
                    finished = true
                    cont.resume(throwing: NSError(domain: "PhotoSender", code: 2,
                                                  userInfo: [NSLocalizedDescriptionKey: "Загрузка фото отменена"]))
                    return
                }
                if let error = info?[PHImageErrorKey] as? Error {
                    finished = true
                    cont.resume(throwing: error)
                    return
                }
                if let imageData {
                    finished = true
                    cont.resume(returning: imageData)
                    return
                }
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if !degraded {
                    finished = true
                    cont.resume(returning: nil)
                }
            }
        }
        guard let data, !data.isEmpty else {
            throw NSError(domain: "PhotoSender", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "Не удалось прочитать фото из галереи"])
        }
        try data.write(to: fileURL, options: .atomic)
        return PreparedUpload(url: fileURL, name: name, mime: mimeType(for: name))
    }

    nonisolated static func mimeType(for name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "heic": return "image/heic"
        case "heif": return "image/heif"
        case "tif", "tiff": return "image/tiff"
        case "mov": return "video/quicktime"
        case "mp4": return "video/mp4"
        case "m4v": return "video/x-m4v"
        case "3gp": return "video/3gpp"
        default: return "application/octet-stream"
        }
    }

    // MARK: - Загрузка на Android

    nonisolated static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 600
        config.timeoutIntervalForResource = 3600
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }

    nonisolated static func percentEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    nonisolated static func upload(
        session: URLSession, host: String, port: Int,
        name: String, mime: String, fileURL: URL
    ) async throws -> String {
        let encoded = percentEncode(name)
        guard let url = URL(string: "http://\(host):\(port)/api/upload?name=\(encoded)") else {
            throw NSError(domain: "PhotoSender", code: 4,
                          userInfo: [NSLocalizedDescriptionKey: "Неверный адрес Android"])
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        request.setValue(encoded, forHTTPHeaderField: "X-File-Name")
        request.setValue(mime, forHTTPHeaderField: "X-File-Type")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.upload(for: request, fromFile: fileURL)
        } catch {
            throw NSError(domain: "PhotoSender", code: 5, userInfo: [
                NSLocalizedDescriptionKey: "Нет связи с Android (\(host):\(port)). Проверьте Wi‑Fi и что сервер запущен. \(error.localizedDescription)"
            ])
        }
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "PhotoSender", code: 6,
                          userInfo: [NSLocalizedDescriptionKey: "Нет ответа от Android"])
        }
        if http.statusCode == 403 {
            throw NSError(domain: "PhotoSender", code: 7, userInfo: [
                NSLocalizedDescriptionKey: "Android отклонил этот IP (403). Очистите поле «IP iPhone» в приложении Android или впишите адрес iPhone."
            ])
        }
        guard (200...299).contains(http.statusCode) else {
            throw NSError(domain: "PhotoSender", code: 8, userInfo: [
                NSLocalizedDescriptionKey: "Ошибка сервера Android: HTTP \(http.statusCode)"
            ])
        }
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let status = obj["status"] as? String {
            return status
        }
        return "unknown"
    }
}

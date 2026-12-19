import SwiftUI
import UniformTypeIdentifiers
import ImageIO

struct VehicleStickerImage: View {
    @AppStorage private var data: Data
    init(vin: String) { _data = AppStorage(wrappedValue: Data(), "chery.vehicleSticker." + vin) }
    var body: some View {
        Group {
            if let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Image(systemName: "car.side.fill").resizable().scaledToFit()
                    .foregroundStyle(LinearGradient(colors: [.white, .gray], startPoint: .top, endPoint: .bottom))
            }
        }.accessibilityLabel("车辆贴纸")
    }
}

struct VehicleStickerSettingsView: View {
    let car: Vehicle
    @AppStorage private var data: Data
    @State private var importing = false
    @State private var error: String?
    @State private var message: String?
    init(car: Vehicle) {
        self.car = car
        _data = AppStorage(wrappedValue: Data(), "chery.vehicleSticker." + car.vin)
    }
    var body: some View {
        Form {
            Section {
                LabeledContent("车辆", value: car.name)
                VehicleStickerImage(vin: car.vin).frame(height: 140).frame(maxWidth: .infinity)
                Button("从文件选择图片") { importing = true }
                if !data.isEmpty { Button("恢复默认车图", role: .destructive) { data = Data(); message = nil } }
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            } header: { Text("首页车辆贴纸") } footer: {
                Text("支持 PNG、JPEG，单帧图片不超过 2 MB，宽高不超过 4096 像素。推荐横向透明 PNG；自动缩小并保留完整比例，不裁切。按车辆保存在本机，不上传。")
            }
        }.navigationTitle("车辆贴纸")
            .sheet(isPresented: $importing) {
                VehicleStickerDocumentPicker { result in
                importing = false
                do {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    // Some file providers report valid PNG/JPEG as generic data.
                    // Validate actual bytes instead of excluding those files in the picker.
                    if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 2 * 1024 * 1024 { throw StickerError.invalid }
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    let input = try handle.read(upToCount: 2 * 1024 * 1024 + 1) ?? Data()
                    guard input.count <= 2 * 1024 * 1024,
                          let source = CGImageSourceCreateWithData(input as CFData, nil),
                          CGImageSourceGetCount(source) == 1,
                          let type = CGImageSourceGetType(source),
                          [UTType.png.identifier, UTType.jpeg.identifier].contains(type as String),
                          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                          let width = properties[kCGImagePropertyPixelWidth] as? Int,
                          let height = properties[kCGImagePropertyPixelHeight] as? Int,
                          (1...4096).contains(width), (1...4096).contains(height),
                          let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                            kCGImageSourceCreateThumbnailFromImageAlways: true,
                            kCGImageSourceThumbnailMaxPixelSize: 512,
                            kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary),
                          let encoded = UIImage(cgImage: thumbnail).pngData(), encoded.count <= 1024 * 1024 else { throw StickerError.invalid }
                    data = encoded
                    message = "贴纸已替换，返回首页即可查看。"
                } catch CocoaError.userCancelled { }
                catch { self.error = "导入失败，请选择符合格式、大小和尺寸要求的 PNG 或 JPEG 图片。" }
            }
            }
            .alert("无法导入贴纸", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("好") { error = nil }
            } message: { Text(error ?? "") }
    }
    private enum StickerError: Error { case invalid }
}

private struct VehicleStickerDocumentPicker: UIViewControllerRepresentable {
    let completion: (Result<URL, Error>) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(completion: completion) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.shouldShowFileExtensions = true
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completion: (Result<URL, Error>) -> Void
        init(completion: @escaping (Result<URL, Error>) -> Void) { self.completion = completion }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { completion(.success(url)) }
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            completion(.failure(CocoaError(.userCancelled)))
        }
    }
}

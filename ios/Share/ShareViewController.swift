import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController, UIDocumentPickerDelegate {
  private let preview = UITextView()
  private let status = UILabel()
  private let saveButton = UIButton(type: .system)
  private var message: LukSharedMessage?
  private var exported: URL?
  private var useFiles = false

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    preferredContentSize = CGSize(width: 380, height: 370)
    let heading = UILabel()
    heading.text = "分享至 LukMusic"
    heading.font = .preferredFont(forTextStyle: .headline)
    preview.font = .preferredFont(forTextStyle: .body)
    preview.isEditable = false
    status.font = .preferredFont(forTextStyle: .footnote)
    status.numberOfLines = 0
    status.text = "正在读取分享…"
    saveButton.setTitle("存入 LukMusic", for: .normal)
    saveButton.isEnabled = false
    saveButton.addTarget(self, action: #selector(save), for: .touchUpInside)
    let cancel = UIButton(type: .system)
    cancel.setTitle("取消", for: .normal)
    cancel.addTarget(self, action: #selector(cancelShare), for: .touchUpInside)
    let actions = UIStackView(arrangedSubviews: [cancel, saveButton])
    actions.distribution = .equalSpacing
    let stack = UIStackView(arrangedSubviews: [heading, preview, status, actions])
    stack.axis = .vertical
    stack.spacing = 12
    stack.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(stack)
    let guide = view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 18),
      stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -18),
      stack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 16),
      stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -16),
    ])
    let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
    let text = items.compactMap { $0.attributedContentText?.string }
    load(items.flatMap { $0.attachments ?? [] }[...], parts: text)
  }

  private func load(_ providers: ArraySlice<NSItemProvider>, parts: [String]) {
    guard let provider = providers.first else {
      do {
        var seen = Set<String>()
        let content = parts.filter { !$0.isEmpty && seen.insert($0).inserted }.joined(separator: "\n")
        let value = try LukSharedMessage(text: content)
        message = value
        preview.text = value.text
        status.text = LukSharedInbox.sharedDirectory == nil
          ? "保存文稿后，在 LukMusic「导入歌单 → 系统分享」打开它。"
          : nil
        saveButton.setTitle(LukSharedInbox.sharedDirectory == nil ? "保存到文件…" : "存入 LukMusic", for: .normal)
        saveButton.isEnabled = true
      } catch { status.text = error.localizedDescription }
      return
    }
    guard let type = [UTType.url, .plainText, .text].first(where: {
      provider.hasItemConformingToTypeIdentifier($0.identifier)
    }) else {
      load(providers.dropFirst(), parts: parts)
      return
    }
    provider.loadItem(forTypeIdentifier: type.identifier, options: nil) { [weak self] item, error in
      DispatchQueue.main.async {
        guard let self = self else { return }
        if let error = error { self.status.text = error.localizedDescription; return }
        let text: String?
        if let url = item as? URL {
          guard !url.isFileURL else { self.status.text = "此入口支持文字或网页链接"; return }
          text = url.absoluteString
        } else if let string = item as? String { text = string }
        else if let rich = item as? NSAttributedString { text = rich.string }
        else if let data = item as? Data { text = String(data: data, encoding: .utf8) }
        else { text = nil }
        guard let value = text else { self.status.text = "无法读取分享的文字或链接"; return }
        self.load(providers.dropFirst(), parts: parts + [value])
      }
    }
  }

  @objc private func save() {
    guard let message = message else { return }
    saveButton.isEnabled = false
    do {
      if !useFiles, let shared = LukSharedInbox.sharedDirectory {
        _ = try LukSharedInbox.save(message, in: shared)
        extensionContext?.completeRequest(returningItems: nil)
      } else {
        let source = try LukSharedInbox.save(message, in: FileManager.default.temporaryDirectory)
        exported = source
        let picker = UIDocumentPickerViewController(forExporting: [source], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
      }
    } catch {
      useFiles = true
      status.text = "\(error.localizedDescription)。可以改用“文件”保存文稿。"
      saveButton.setTitle("保存到文件…", for: .normal)
      saveButton.isEnabled = true
    }
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard !urls.isEmpty else { documentPickerWasCancelled(controller); return }
    clearExport()
    extensionContext?.completeRequest(returningItems: nil)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    clearExport()
    saveButton.isEnabled = true
  }

  private func clearExport() {
    if let url = exported { try? FileManager.default.removeItem(at: url) }
    exported = nil
  }

  @objc private func cancelShare() {
    clearExport()
    extensionContext?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
  }
}

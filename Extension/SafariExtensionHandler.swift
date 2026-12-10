import SafariServices

final class SafariExtensionHandler: SFSafariExtensionHandler {
    private static let writer = DispatchQueue(label: "PostSaver.write", qos: .userInitiated)

    override func validateContextMenuItem(withCommand command: String, in page: SFSafariPage,
                                          userInfo: [String: Any]?, validationHandler: @escaping (Bool, String?) -> Void) {
        validationHandler(command != "save-post" || userInfo?["token"] as? String == nil, nil)
    }

    override func contextMenuItemSelected(withCommand command: String, in page: SFSafariPage, userInfo: [String: Any]?) {
        guard command == "save-post", let token = userInfo?["token"] as? String else { return }
        let language = (try? Destination().language) ?? "en"
        page.dispatchMessageToScript(withName: "capture", userInfo: ["token": token, "lang": language])
    }

    override func messageReceivedFromContainingApp(withName name: String, userInfo: [String: Any]?) {
        guard name == "destination-changed" else { return }
        Self.writer.async { try? Destination().withFolder { _ in () } }
    }

    override func messageReceived(withName name: String, from page: SFSafariPage, userInfo: [String: Any]?) {
        guard name == "write-post", let userInfo else { return }
        Self.writer.async {
            let message: String
            let failed: Bool
            Localized.language = (try? Destination().language) ?? "en"
            do {
                let post = try Post(message: userInfo)
                message = try Destination().withFolder { folder in
                    let result = try NoteStore(root: folder).save(post)
                    let text = Localized.string(result.created ? "Saved to " : "Already saved to ") + folder.lastPathComponent + "/" + result.path
                    guard result.failedMedia > 0 else { return text }
                    return text + " · " + String(format: Localized.string("%d file(s) could not be downloaded and were linked instead"), result.failedMedia)
                }
                failed = false
            } catch {
                message = Localized.string("Could not save the post. ") + error.localizedDescription
                failed = true
            }
            DispatchQueue.main.async {
                page.dispatchMessageToScript(withName: "save-result", userInfo: ["text": message, "failed": failed])
            }
        }
    }
}

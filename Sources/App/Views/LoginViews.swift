import SwiftUI
import UIKit
import WebKit

public struct CookieLoginSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var rawInput: String = ""
    @State private var busy = false
    @State private var errorText: String?

    public var body: some View {
        NavigationStack {
            Form {
                Section("粘贴喜马拉雅极速版 Cookie 或凭据 JSON") {
                    TextEditor(text: $rawInput)
                        .frame(minHeight: 140)
                        .font(.footnote.monospaced())
                    Button("从剪贴板粘贴") {
                        if let str = UIPasteboard.general.string {
                            rawInput = str
                        }
                    }
                }
                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    Button {
                        submit()
                    } label: {
                        HStack {
                            Spacer()
                            if busy { ProgressView() } else { Text("导入并登录").fontWeight(.semibold) }
                            Spacer()
                        }
                    }
                    .disabled(busy || rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Section("说明") {
                    Text("支持直接粘贴标准 Cookie（包含 1&_token 与 1&_device），或从其他设备 XMPro 导出的 Cookie 字符串 / JSON。")
                        .font(.caption)
                        .foregroundStyle(palette.textSecondary)
                }
            }
            .navigationTitle("Cookie 登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
    }

    private func submit() {
        busy = true
        errorText = nil
        Task {
            do {
                try await vm.signInWithCookie(rawInput)
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}

public struct SmsLoginSheet: View {
    @ObservedObject var vm: MainViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    @State private var phone: String = ""
    @State private var code: String = ""
    @State private var challengeId: String?
    @State private var makePrimary: Bool = true
    @State private var showGeetest: Bool = false
    @State private var busy: Bool = false
    @State private var errorText: String?

    public var body: some View {
        NavigationStack {
            Form {
                Section("手机号") {
                    TextField("请输入手机号（如 13800138000）", text: $phone)
                        .keyboardType(.phonePad)
                        .onChange(of: phone) { val in
                            let filtered = val.filter { $0.isNumber || $0 == "+" }
                            if filtered != val || filtered.count > 19 {
                                phone = String(filtered.prefix(19))
                            }
                        }

                    Button {
                        errorText = nil
                        showGeetest = true
                    } label: {
                        HStack {
                            Spacer()
                            if busy && challengeId == nil {
                                ProgressView()
                            } else {
                                Text(challengeId == nil ? "安全验证并发送短信" : "重新验证并发送短信")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(busy || phone.count < 6)
                }

                if challengeId != nil {
                    Section("短信验证码（10 分钟内有效，最多尝试 5 次）") {
                        TextField("4-8 位数字验证码", text: $code)
                            .keyboardType(.numberPad)
                            .onChange(of: code) { val in
                                let filtered = val.filter { $0.isNumber }
                                if filtered != val || filtered.count > 8 {
                                    code = String(filtered.prefix(8))
                                }
                            }
                        Toggle("设为主账号", isOn: $makePrimary)

                        Button {
                            verify()
                        } label: {
                            HStack {
                                Spacer()
                                if busy { ProgressView() } else { Text("验证并登录").fontWeight(.semibold) }
                                Spacer()
                            }
                        }
                        .disabled(busy || code.count < 4)
                    }
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("短信验证码登录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        vm.cancelSmsLogin()
                        dismiss()
                    }
                }
            }
            .onAppear {
                vm.cancelSmsLogin()
            }
            .sheet(isPresented: $showGeetest) {
                GeetestCaptchaSheet(captchaId: XmlyLogin.captchaId) { fields in
                    showGeetest = false
                    sendSms(with: fields)
                } onCancel: {
                    showGeetest = false
                }
                .presentationDetents([.medium, .large])
            }
        }
    }

    private func sendSms(with fields: [String: String]) {
        busy = true
        errorText = nil
        Task {
            do {
                challengeId = try await vm.sendSms(mobile: phone, geetest: fields)
                vm.showToast("短信验证码已发送")
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }

    private func verify() {
        guard let cid = challengeId else { return }
        busy = true
        errorText = nil
        Task {
            do {
                try await vm.verifySms(challengeId: cid, code: code, makePrimary: makePrimary)
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            busy = false
        }
    }
}

private struct GeetestCaptchaSheet: View {
    let captchaId: String
    let onSuccess: ([String: String]) -> Void
    let onCancel: () -> Void

    @State private var statusText: String = "正在加载安全验证…"
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                if let errorText {
                    Text(errorText)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                        .padding()
                } else {
                    Text(statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                    GeetestWebViewRepresentable(
                        captchaId: captchaId,
                        onReady: { statusText = "请完成下方验证后自动发送短信" },
                        onSuccess: onSuccess,
                        onError: { errorText = "安全验证未完成，请关闭后重试或使用 Cookie 登录。" },
                        onClose: onCancel
                    )
                    .frame(maxWidth: .infinity, minHeight: 380)
                }
                Spacer()
            }
            .navigationTitle("安全验证")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", action: onCancel)
                }
            }
        }
    }
}

private struct GeetestWebViewRepresentable: UIViewRepresentable {
    let captchaId: String
    let onReady: () -> Void
    let onSuccess: ([String: String]) -> Void
    let onError: () -> Void
    let onClose: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(captchaId: captchaId, onReady: onReady, onSuccess: onSuccess, onError: onError, onClose: onClose)
    }

    func makeUIView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: "xmlyCaptcha")
        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.websiteDataStore = .nonPersistent()

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = XmlyUserAgent.mobileWeb
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.loadHTMLString(htmlString(), baseURL: URL(string: "https://static.geetest.com/"))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.navigationDelegate = nil
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "xmlyCaptcha")
    }

    private func htmlString() -> String {
        let escapedId = captchaId.replacingOccurrences(of: "\"", with: "")
        return """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
        <style>body{font:-apple-system-body;text-align:center;padding:16px;color:#666;background:transparent;}</style>
        </head><body><p id="status">正在加载安全验证…</p>
        <script>
        (function(){
          function emit(kind,payload){
            if(window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.xmlyCaptcha){
              window.webkit.messageHandlers.xmlyCaptcha.postMessage({kind:kind, payload:payload || null});
            }
          }
          function fail(){
            document.getElementById('status').textContent='安全验证加载失败，请关闭后重试';
            emit('error');
          }
          function start(){
            if(typeof initGeetest4!=='function'){ fail(); return; }
            initGeetest4({captchaId:"\(escapedId)", product:'bind', language:'zho', protocol:'https://', onError:fail, offlineCb:fail}, function(captcha){
              captcha.onReady(function(){
                document.getElementById('status').textContent='请完成安全验证';
                emit('ready');
                captcha.showCaptcha();
              }).onSuccess(function(){
                var v=captcha.getValidate();
                if(!v){ fail(); return; }
                var out={captcha_id:"\(escapedId)"};
                ['lot_number','pass_token','gen_time','captcha_output'].forEach(function(k){ out[k]=v[k]; });
                emit('success', JSON.stringify(out));
              }).onError(fail).onClose(function(){ emit('close'); });
            });
          }
          var s=document.createElement('script');
          s.src='https://static.geetest.com/v4/gt4.js';
          s.onload=start; s.onerror=fail;
          document.head.appendChild(s);
        })();
        </script></body></html>
        """
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let captchaId: String
        let onReady: () -> Void
        let onSuccess: ([String: String]) -> Void
        let onError: () -> Void
        let onClose: () -> Void
        private var finished = false

        init(
            captchaId: String,
            onReady: @escaping () -> Void,
            onSuccess: @escaping ([String: String]) -> Void,
            onError: @escaping () -> Void,
            onClose: @escaping () -> Void
        ) {
            self.captchaId = captchaId
            self.onReady = onReady
            self.onSuccess = onSuccess
            self.onError = onError
            self.onClose = onClose
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard !finished,
                  let body = message.body as? [String: Any],
                  let kind = body["kind"] as? String else { return }
            DispatchQueue.main.async {
                switch kind {
                case "ready":
                    self.onReady()
                case "success":
                    guard let jsonStr = body["payload"] as? String,
                          let data = jsonStr.data(using: .utf8),
                          let dict = try? JSONSerialization.jsonObject(with: data) as? [String: String],
                          XmlyLogin.fields.allSatisfy({ !(dict[$0] ?? "").isEmpty }),
                          dict["captcha_id"]?.lowercased() == self.captchaId.lowercased() else {
                        self.onError()
                        return
                    }
                    self.finished = true
                    self.onSuccess(dict)
                case "close":
                    self.finished = true
                    self.onClose()
                default:
                    self.onError()
                }
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            if url.scheme == "about" {
                decisionHandler(.allow)
                return
            }
            let host = (url.host ?? "").lowercased()
            let allowed = ["geetest.com", "geevisit.com", "gsensebot.com"].contains {
                host == $0 || host.hasSuffix(".\($0)")
            }
            decisionHandler(allowed ? .allow : .cancel)
        }
    }
}

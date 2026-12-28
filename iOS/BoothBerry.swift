import SwiftUI
import WebKit
import Charts

@main
struct BoothBerry: App {
    var body: some Scene {
        WindowGroup { Home() }
    }
}

struct ProductSales: Identifiable {
    let id: Int
    let name: String
    let count: Int
    let revenue: Int
}

struct Home: View {
    @State private var language = "en"
    @State private var dark: Bool? = nil
    private func tr(_ en: String, _ ru: String, _ uk: String) -> String {
        language == "ru" ? ru : (language == "uk" ? uk : en)
    }
    @State private var products: [ProductSales] = []
    @State private var showReport = false
    @State private var market = ""
    var body: some View {
        NavigationStack {
            Register(products: $products, market: $market, language: $language, dark: $dark)
                .navigationTitle(tr("Market register", "Касса ярмарки", "Каса ярмарку"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    Button(tr("Insights", "Аналитика", "Аналітика"), systemImage: "chart.bar.fill") { showReport = true }
                }
                .sheet(isPresented: $showReport) {
                    NavigationStack {
                        List {
                            Section(tr("Revenue by product · USD", "Выручка по товарам · USD", "Виторг за товарами · USD")) {
                                if products.isEmpty {
                                    Text(tr("Add products in Market & stock.", "Добавь товары на вкладке «Склад».", "Додай товари на вкладці «Склад»."))
                                } else {
                                    Chart(products.prefix(8).map { $0 }) { p in
                                        BarMark(x: .value("Revenue", Double(p.revenue)/100),
                                                y: .value("Product", String(p.id + 1) + " " + p.name))
                                            .foregroundStyle(.pink.gradient)
                                    }.frame(height: CGFloat(max(160, min(8, products.count) * 44)))
                                }
                            }
                            Section(tr("All products", "Все товары", "Усі товари")) {
                                ForEach(products) { p in
                                    HStack {
                                        VStack(alignment: .leading) {
                                            Text(p.name)
                                            Text(String(p.count) + tr(" sold", " продано", " продано")).font(.caption)
                                        }
                                        Spacer()
                                        Text(Double(p.revenue)/100, format: .currency(code: "USD"))
                                    }
                                }
                            }
                            Section(tr("Privacy", "Конфиденциальность", "Конфіденційність")) {
                                Text(tr("Market data stays in the app on this device and may be included in device backups. No analytics, tracking or developer servers. You choose when to export and where to share files. New market replaces the current data. Uninstalling removes local app data. Exported files must be deleted separately.", "Данные хранятся на устройстве и могут попасть в резервную копию. Нет отслеживания или передачи на сервер разработчика. Новая ярмарка заменяет старую. Удаление приложения стирает локальные данные. Экспортированные файлы удаляются отдельно.", "Дані зберігаються на пристрої та можуть потрапити до резервної копії. Немає відстеження або передачі на сервер розробника. Новий ярмарок замінює попередній. Видалення застосунку стирає локальні дані. Експортовані файли видаляються окремо."))
                            }
                        }
                        .navigationTitle(market)
                        .toolbar { Button(tr("Done", "Готово", "Готово")) { showReport = false } }
                    }
                }
        }.preferredColorScheme(dark.map { $0 ? ColorScheme.dark : ColorScheme.light })
    }
}

struct Register: UIViewRepresentable {
    @Binding var products: [ProductSales]
    @Binding var market: String
    @Binding var language: String
    @Binding var dark: Bool?
    func makeCoordinator() -> Bridge { Bridge(parent: self) }
    func makeUIView(context: Context) -> WKWebView {
        let bridge = context.coordinator
        let config = WKWebViewConfiguration()
        let c = config.userContentController
        for key in ["save", "report", "exportFile"] { c.add(bridge, name: key) }
        var script = ""
        if FileManager.default.fileExists(atPath: bridge.url.path) {
            do {
                let data = try Data(contentsOf: bridge.url)
                let text = try JSONEncoder().encode(String(decoding: data, as: UTF8.self))
                script = "window.initialMarket=" + String(decoding: text, as: UTF8.self)
            } catch { script = "window.readFailed=true" }
        }
        c.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let web = WKWebView(frame: .zero, configuration: config)
        web.uiDelegate = bridge
        if let url = Bundle.main.url(forResource: "Register", withExtension: "html") {
            web.loadFileURL(url, allowingReadAccessTo: url)
        }
        return web
    }
    func updateUIView(_ web: WKWebView, context: Context) {}
    final class Bridge: NSObject, WKScriptMessageHandler, WKUIDelegate {
        let parent: Register
        let url = URL.documentsDirectory.appendingPathComponent("market.json")
        init(parent: Register) { self.parent = parent }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let web = message.webView else { return }
            do {
                if message.name == "save", let text = message.body as? String {
                    try Data(text.utf8).write(to: url, options: .atomic)
                } else if message.name == "exportFile", let args = message.body as? [String],
                          args.count == 2, ["sales.csv","backup.json"].contains(args[0]) {
                    let file = FileManager.default.temporaryDirectory.appendingPathComponent("BoothBerry-" + args[0])
                    try Data(args[1].utf8).write(to: file, options: .atomic)
                    let panel = UIActivityViewController(activityItems: [file], applicationActivities: nil)
                    panel.popoverPresentationController?.sourceView = web
                    panel.popoverPresentationController?.sourceRect = CGRect(x: web.bounds.midX, y: web.bounds.midY, width: 1, height: 1)
                    panel.completionWithItemsHandler = { _,_,_,_ in try? FileManager.default.removeItem(at: file) }
                    web.window?.rootViewController?.present(panel, animated: true)
                } else if message.name == "report", let text = message.body as? String,
                          let d = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String:Any],
                          let items = d["items"] as? [[Any]], let sales = d["sales"] as? [[Any]] {
                    var rows = [ProductSales]()
                    var counts = Array(repeating: 0, count: items.count)
                    for sale in sales where sale.count == 4 {
                        if let q = sale[2] as? [Int] {
                            for i in q.indices where i < counts.count { counts[i] += q[i] }
                        }
                    }
                    for (i,item) in items.enumerated() where item.count == 4 {
                        guard let name = item[0] as? String, let price = item[1] as? Int else { continue }
                        rows.append(ProductSales(id: i, name: name, count: counts[i], revenue: price * counts[i]))
                    }
                    parent.language = d["language"] as? String ?? "en"
                    parent.dark = d["dark"] as? Bool
                    parent.products = rows.sorted { $0.revenue > $1.revenue }
                    parent.market = d["name"] as? String ?? "Market"
                }
            } catch {
                if message.name == "save" { web.evaluateJavaScript("available=false;draw()", completionHandler: nil) }
                web.evaluateJavaScript("alert('File operation failed. Check storage and export a backup.')", completionHandler: nil)
            }
        }
        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
            guard let root = webView.window?.rootViewController else { completionHandler(false); return }
            let dialog = UIAlertController(title: "BoothBerry", message: message, preferredStyle: .alert)
            dialog.addAction(UIAlertAction(title: parent.language == "ru" ? "Отмена" : (parent.language == "uk" ? "Скасувати" : "Cancel"), style:.cancel) { _ in completionHandler(false) })
            dialog.addAction(UIAlertAction(title: parent.language == "ru" ? "Продолжить" : (parent.language == "uk" ? "Продовжити" : "Continue"), style:.destructive) { _ in completionHandler(true) })
            root.present(dialog, animated:true)
        }
        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
            guard let root = webView.window?.rootViewController else { completionHandler(); return }
            let dialog = UIAlertController(title:"BoothBerry", message:message, preferredStyle:.alert)
            dialog.addAction(UIAlertAction(title:"OK", style:.default) { _ in completionHandler() })
            root.present(dialog, animated:true)
        }
    }
}

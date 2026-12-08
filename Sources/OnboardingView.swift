import SwiftUI
import ApplicationServices

struct OnboardingView: View {
    @ObservedObject var studio: Studio
    @ViewState private var controlAllowed = Studio.controlAllowed
    @ViewState private var recordingAllowed = Studio.recordingAllowed

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 13) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 58, height: 58)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Настройте Click").font(.title2.bold())
                    Text("Разрешите управление вводом, чтобы запускать свои сценарии.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(spacing: 15) {
                permissionRow(title: "Управление мышью и клавиатурой", detail: "Для воспроизведения сценариев.", allowed: controlAllowed, action: studio.requestAccess)
                Divider()
                permissionRow(title: "Мониторинг ввода", detail: "Для записи действий в других приложениях.", allowed: recordingAllowed, action: studio.requestRecordingAccess)
            }
            .padding(16).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 7) {
                Label("F\(studio.preferences.recordFunctionKey) — запись · F\(studio.preferences.playFunctionKey) — запуск · F\(studio.preferences.stopFunctionKey) — стоп", systemImage: "keyboard")
                    .font(.callout.weight(.medium))
                Text("На клавиатуре Mac может понадобиться Fn. Клавиши и задержки меняются в настройках.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Text("Если разрешение уже включено, а функция недоступна, полностью завершите Click и откройте его снова.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Text("Создайте сценарий из шаблона кнопкой «+», выберите рабочую область и запустите его. Запись действий и остановка доступны кнопками и горячими клавишами.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Проверить доступ") { refresh() }
                Spacer()
                Button("Готово") { studio.completeOnboarding() }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .padding(26).frame(width: 570)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func permissionRow(title: String, detail: String, allowed: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: allowed ? "checkmark.circle.fill" : "lock.circle")
                .font(.title2).foregroundStyle(allowed ? accent : Color.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(allowed ? "Доступ разрешён" : detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            if !allowed { Button("Разрешить…", action: action) }
        }
    }

    private func refresh() {
        controlAllowed = Studio.controlAllowed
        recordingAllowed = Studio.recordingAllowed
    }
}

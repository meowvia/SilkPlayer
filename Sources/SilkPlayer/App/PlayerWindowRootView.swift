import SwiftUI
import AppKit

/// Root view for each SilkPlayer window instance, managing its isolated PlayerCore and PlaylistManager lifecycle.
/// Strictly pure `init()` (no @Observable mutations during SwiftUI layout pass; see ISSUE-028 / ISSUE-029).
@MainActor
public struct PlayerWindowRootView: View {
    @State private var player = PlayerCore()
    @State private var navigationModel = AppNavigationModel()
    @State private var playlistManager = PlaylistManager(isPersistenceEnabled: false, autoRestore: false)
    @State private var sessionId: UUID
    @State private var isSecondaryWindow: Bool
    @Environment(\.openWindow) private var openWindow

    public init(requestedSessionId: UUID = UUID()) {
        let prepared = PlayerWindowManager.shared.peekPreparedWindowLaunch(for: requestedSessionId)
        let hasExistingPrimary = PlayerWindowManager.shared.sessions.contains(where: {
            !$0.isSecondaryWindow && ($0.window?.isVisible == true || $0.window?.isMiniaturized == true || $0.window?.styleMask.contains(.fullScreen) == true)
        })
        let resolvedSecondary = prepared?.isSecondaryWindow ?? hasExistingPrimary
        self._sessionId = State(initialValue: requestedSessionId)
        self._isSecondaryWindow = State(initialValue: resolvedSecondary)
    }

    public var body: some View {
        AppShellView(
            player: player,
            playlistManager: playlistManager,
            navigationModel: navigationModel,
            sessionId: sessionId,
            isSecondaryWindow: isSecondaryWindow
        )
        .onAppear {
            PlayerWindowManager.shared.openSessionWindowAction = { [openWindow] requestedId in
                openWindow(id: "playerWindow", value: requestedId)
            }
            PlayerWindowManager.shared.openWindowAction = { [openWindow] in
                openWindow(id: "playerWindow", value: UUID())
            }
        }
    }
}

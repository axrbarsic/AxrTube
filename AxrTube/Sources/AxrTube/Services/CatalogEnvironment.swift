import SwiftUI
import AxrTubeCore

public extension EnvironmentValues {
    /// Клиент YouTube для экранов. Без назначенного запросы идут без аккаунта.
    @Entry var innerTubeAPI = InnerTubeAPI()
}

import Foundation
import SwiftData

enum FocusBarModelContainerFactory {
    static let appGroupIdentifier = "group.aungmyokyaw.com.FocusBar"
    static let cloudKitContainerIdentifier = "iCloud.aungmyokyaw.com.FocusBar"

    static var schema: Schema {
        Schema([
            Session.self,
            DailyStats.self,
            Achievement.self,
            Project.self,
        ])
    }

    static func makeContainer(defaults: UserDefaults = .standard, inMemoryOnly: Bool = false) -> ModelContainer {
        if inMemoryOnly {
            let memConfig = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            return try! ModelContainer(for: schema, configurations: [memConfig])
        }

        let iCloudEnabled = defaults.bool(forKey: UserDefaultsKeys.iCloudSyncEnabled)
        let cloudKitDB: ModelConfiguration.CloudKitDatabase = iCloudEnabled
            ? .private(cloudKitContainerIdentifier)
            : .none

        let primaryConfig = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: cloudKitDB
        )

        do {
            return try ModelContainer(for: schema, configurations: [primaryConfig])
        } catch {
            LoggingService.logError(
                .dataError("Primary ModelContainer creation failed (iCloud=\(iCloudEnabled)): \(error.localizedDescription)"),
                context: "FocusBarModelContainerFactory"
            )
            // Fallback to local-only store if CloudKit container isn't provisioned
            if iCloudEnabled {
                let localConfig = ModelConfiguration(
                    schema: schema,
                    isStoredInMemoryOnly: false,
                    cloudKitDatabase: .none
                )
                if let localContainer = try? ModelContainer(for: schema, configurations: [localConfig]) {
                    return localContainer
                }
            }
            let fallbackConfig = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            return try! ModelContainer(for: schema, configurations: [fallbackConfig])
        }
    }
}

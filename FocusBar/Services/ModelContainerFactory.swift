import Foundation
import SwiftData

enum FocusBarModelContainerFactory {
    static let appGroupIdentifier = "group.aungmyokyaw.com.FocusBar"

    static var schema: Schema {
        Schema([
            Session.self,
            DailyStats.self,
            Achievement.self,
            Project.self,
        ])
    }

    static func makeContainer(defaults: UserDefaults = .standard, inMemoryOnly: Bool = false) -> ModelContainer {
        _ = defaults
        if inMemoryOnly {
            let memConfig = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            do {
                return try ModelContainer(for: schema, configurations: [memConfig])
            } catch {
                preconditionFailure("Failed to create in-memory ModelContainer: \(error)")
            }
        }

        let primaryConfig = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )

        do {
            return try ModelContainer(for: schema, configurations: [primaryConfig])
        } catch {
            LoggingService.logError(
                .dataError("Primary ModelContainer creation failed: \(error.localizedDescription)"),
                context: "FocusBarModelContainerFactory"
            )
            let fallbackConfig = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            do {
                return try ModelContainer(for: schema, configurations: [fallbackConfig])
            } catch {
                preconditionFailure("Failed to create fallback ModelContainer: \(error)")
            }
        }
    }
}

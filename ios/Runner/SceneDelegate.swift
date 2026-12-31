import CloudKit
import Flutter
import UIKit

/// Receives the invitation when someone opens a shared-ledger link.
class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
  ) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    if let metadata = connectionOptions.cloudKitShareMetadata { Native.shared.accept(metadata) }
  }

  override func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
    Native.shared.accept(cloudKitShareMetadata)
  }
}

import Foundation
import MoonshineVoice

/// Why there is no speech model, in words for the user. `underlying` is for the log.
public struct SpeechModelProblem: Error, CustomStringConvertible {
  public let code: HelperMessage.ErrorCode
  public let description: String
  public let underlying: any Error

  init(_ error: any Error) {
    underlying = error
    // The downloader wraps a connection lost partway as a failure to write the file.
    let cause: any Error =
      if case AssetDownloadError.fileWrite(_, let wrapped) = error { wrapped } else { error }
    (code, description) =
      switch cause {
      case is MoonshineError: (.modelLoad, "The speech model could not be loaded.")
      case AssetDownloadError.insufficientSpace:
        (.modelNoSpace, "There is not enough free disk space for the speech model.")
      case is AssetDownloadError: (.modelDownload, "The speech model could not be downloaded.")
      case URLError.notConnectedToInternet:
        (
          .modelOffline, "The speech model could not be downloaded because this Mac is offline."
        )
      case let error as NSError where error.domain == NSCocoaErrorDomain:
        (.modelSave, "The speech model could not be saved on this Mac.")
      // What is left is the network, which does not always fail with a URLError.
      default:
        (
          .modelNetwork,
          "The speech model could not be downloaded. Check the internet connection."
        )
      }
  }
}

extension URLSessionConfiguration {
  /// The downloader's own session allows 120 s for each file, which a slow link needs more than,
  /// and spends all of it waiting when offline.
  public static var speechModelDownload: URLSessionConfiguration {
    let configuration = URLSessionConfiguration.default
    configuration.waitsForConnectivity = false
    // Without any data arriving.
    configuration.timeoutIntervalForRequest = 60
    // For a whole file.
    configuration.timeoutIntervalForResource = 6 * 60 * 60
    return configuration
  }
}

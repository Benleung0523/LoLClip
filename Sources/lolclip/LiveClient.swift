import Foundation

// Riot's Live Client Data API: served by the game itself on loopback while a match is running.
// https://developer.riotgames.com/docs/lol#game-client-api

private final class TrustLoopback: NSObject, URLSessionDelegate {
    // The game uses Riot's self-signed certificate; accept it for loopback only.
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let ps = challenge.protectionSpace
        if ps.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           ps.host == "127.0.0.1" || ps.host == "localhost", let trust = ps.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

private let session: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.timeoutIntervalForRequest = 2
    c.timeoutIntervalForResource = 3
    return URLSession(configuration: c, delegate: TrustLoopback(), delegateQueue: nil)
}()

/// The current match's data, or nil when no match is running (or it is still loading).
func fetchGame() async -> [String: Any]? {
    guard let url = URL(string: liveClientBase + "/liveclientdata/allgamedata"),
          let (data, resp) = try? await session.data(from: url),
          (resp as? HTTPURLResponse)?.statusCode == 200,
          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          obj["gameData"] is [String: Any] else { return nil }
    return obj
}

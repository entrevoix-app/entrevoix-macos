# M05 — safe-delivery-oauth

## Goal
F04/F05: unknown focus cannot receive automatic paste; malformed OAuth callbacks cannot crash app or terminate valid pending login.
Use installed shared network transport instead of duplicate Codex redirect policy.

## Scope
- In: Safe delivery fallback, callback parsing/listener robustness, local deterministic auth tests, duplicate redirect-policy deletion.
- Out: New OAuth providers/protocol changes, token-vault redesign, browser/live-login gate, clipboard behavior redesign, public shared API changes.

## Owns
- `Sources/Entrevoix/Adapters/Delivery/TextDelivery.swift`
- `Sources/Entrevoix/Adapters/Codex/CodexOAuth.swift`
- `Tests/EntrevoixTests/Infrastructure/TextDeliveryTests.swift`
- `Tests/EntrevoixTests/Infrastructure/CodexOAuthTests.swift`

## Interfaces
- Provides: None; existing TextDelivering and CodexAuthenticating signatures preserved.
- Consumes: None across program milestones; existing exported SafeNetworkSession/HTTPTransporting reused unchanged. M01 tooling dependency only.

## Tasks
1. `known-destination-only` — Add regression where trusted AX client resolves no field: `.fallbackCopied`, prepared transcript remains clipboard, zero native writes and paste events. In `deliver`, guard resolved field before secure/native/web path. Route actual transcript `copyAndPaste` through same safe `deliver(..., mode: .paste)` behavior so manual last-transcript delivery cannot bypass secure checks; retain void compatibility method and known clipboard-test behavior through callers. Preserve trailing-space preparation, direct native AX replacement, recognized web fallback, paste failure retention and restore change-count guard. Tests nil focus, recognized secure field, no AX trust, native/web success and paste-event failure; restore only for confirmed attempted known-field paste.
2. `robust-loopback-callback` — Replace trapping unique-key dictionary with bounded parsing that rejects duplicate query names/malformed path/method/state without completing pending authorization. Wait for complete HTTP request header across multiple receives, cap total at 64 KiB; one TCP packet is not one request. Only exact GET callback path + expected state + nonempty unique code succeeds; matching-state OAuth `error` completes safe failure. Unrelated traffic gets safe 400/404 and connection close after send completion, pending valid login remains alive until timeout/cancel. Bind listener explicitly loopback using Network framework, handle listener failed state promptly, start ready listener before browser open, close connection/listener on cancel/timeout. Expose only adapter-internal parser/listener seams for tests. Test duplicate state/code, missing values, wrong path/state/method, fragmented header, size cap, valid callback after unrelated request, cancellation, timeout, listener failure and send completion; no real browser/network-account test required.
3. `one-redirect-policy` — Replace Codex token-client default URLSession/duplicate delegate/policy with existing `SafeNetworkSession` through `HTTPTransporting`. Adapt internal initializer and owned tests to fake transport; grep existing internal initializer callers before change. Preserve form encoding, token fields, PKCE challenge/state, issuer/client/redirect URI, dedicated credential Keychain service and error redaction. Delete unused `ephemeralCodex`, CodexSameOriginRedirectDelegate/Policy only after whole-tree reference search. Token exchange/refresh tests inspect safe request structure without printing secrets; shared NetworkSafetyTests remain oracle for same-origin redirects. No change to CodexCredentialVault behavior beyond initializer transport wiring.

## Acceptance
- A1. TextDeliveryTests proves no focus/no trust/secure field never paste; both `deliver` and compatibility `copyAndPaste` obey guard. Known native/web delivery and clipboard restore remain passing.
- A2. CodexOAuthTests exercises parser on duplicates/malformed input without trap, fragmented/header-size limits, wrong requests leave continuation pending, valid callback completes once, matching-state provider error terminates safely.
- A3. Listener lifecycle tests prove browser opener invoked only after listener ready; failed listener/cancel/timeout clean up once; loopback parameters checked without live account. HTTP response connection closes after send completion.
- A4. Token exchange/refresh/form-encoding tests pass through injected transport; shared same-origin tests pass. Whole-tree search finds no duplicate Codex redirect-policy declaration/reference after deletion. No public shared API/dependency change, no secret logging.

## Gate
```sh
swift build -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors --filter 'CodexOAuthTests|TextDeliveryTests|NetworkSafetyTests|CodexCleanupServiceTests|KeychainStoreTests'
./Scripts/check-coverage.sh
./Scripts/check-architecture.sh
```

## Budget
- Max attempts: 3
- Escalate when: provider protocol requires product scope change, callback test needs real login, platform seam needs third-party dependency, or an initializer consumer lies outside Owns. H02 before auth edits; live OAuth remains H04-only after approval.

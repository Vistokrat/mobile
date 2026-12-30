# Vistokrat for Android changelog

**English** · [Русский](CHANGELOG.ru.md)

## 0.1.15+32

- Adapt the menu, bidding and scores to larger type on narrow screens. Keep the turn, contract and legal cards visible. Cancel a drag when the table resizes.
- Reject stale responses and invalid projections of other hands. Guard against resubmitting an accepted action after a disconnect.
- Use engine `0.1.1+2` with the previous network compatibility identifier. Game rules are unchanged.
- Verify each APK’s minimum Android version. Update AGP and Kotlin and repair Android SDK discovery in CI.

## 0.1.15+31

- Keep the selected pool target when reselecting Sochi. Show the same deal number in the menu and at the table.
- Use the phone language for the first lesson and keep bids, the trump suit and scores readable on narrow screens.
- Let players at a Bluetooth table vote to close a Nova Kakhovka or Gdańsk pool between deals.
- Check the native engine in both Android builds against the pinned Rust source.

## 0.1.14+24

- Check compatibility on admission and seat recovery. Online games require server 0.2.0 with protocol v2.
- Room details show the rule edition and both engine versions. The compatible 0.1.0 engine can keep playing.
- Pin engine v0.1.1 for builds. Local save formats and scoring stay unchanged.

## 0.1.13+23

- The launcher label, menu and recent apps screen now use Vistokrat. The application ID and saved games remain unchanged.
- The build workflow checks out the public engine at the tag in engine.rev without a separate access token.

## 0.1.12+22 · 2026-12-28

- First independently versioned client release. Updated the launcher label and home screen title.
- Preserved the application ID, saved-game format and platform channels.
- Added separate adapters for audio, Bluetooth, seat storage, TLS and Rust calls. A late response after disconnection can no longer restore a seat.
- Tested with engine v0.1.0 and server v0.1.0. The 0.1.12-local variant targets the local test environment.
- Use a separate test device for rollback. Downgrading in place with existing saves is unsupported.

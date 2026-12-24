# Retrec Session Replay SDK for Flutter

Release builds of the Retrec Session Replay SDK for Flutter. Android records sessions through the Retrec Android SDK; on
other platforms every call is a no-op.

| Package | Purpose |
|---|---|
| [`retrec_replay`](packages/retrec_replay) | Core plugin: setup, UI capture with masking, states, screens, events, errors |
| [`retrec_replay_http`](packages/retrec_replay_http) | `RetrecHttpClient` for `package:http` |
| [`retrec_replay_dio`](packages/retrec_replay_dio) | `RetrecDioInterceptor` for Dio |

## Install

Add the packages as git dependencies at a release tag (the latest is `v1.0.3`), with the same tag for all of them:

```yaml
dependencies:
  retrec_replay:
    git:
      url: https://github.com/CorynAI/flutter-replay-releases.git
      path: packages/retrec_replay
      ref: v1.0.3
```

The Android app also needs the Retrec Maven repository, `minSdk` 26 or higher and `compileSdk` 36 or higher; see
[`packages/retrec_replay/README.md`](packages/retrec_replay/README.md) for setup and usage. Release notes are in each
package's `CHANGELOG.md`.

## License

See [LICENSE](LICENSE).

/// Version of the configurator itself (not of the box firmware).
///
/// Set at build time with `--dart-define=APP_VERSION=...`; the release
/// workflow passes the git tag.
const String appVersion =
    String.fromEnvironment('APP_VERSION', defaultValue: 'dev');

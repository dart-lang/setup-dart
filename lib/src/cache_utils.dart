// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:path/path.dart' as path;

/// Parses the `cache` action input (`'true'`, `'false'`, or empty).
bool parseCacheInput(String input) {
  return switch (input.trim().toLowerCase()) {
    '' || 'false' => false,
    'true' => true,
    _ => throw FormatException(
        "Unrecognized cache value '$input'. Expected 'true' or 'false'.",
      ),
  };
}

/// Builds an exact GitHub Actions cache key for a resolved Dart SDK version.
///
/// The trailing `-v1` suffix prevents accidental prefix matches (for example,
/// `arm` matching `arm64`) because GitHub's cache API performs prefix matching
/// on primary keys, and allows bumping the cache layout version if needed.
String sdkCacheKey({
  required String channel,
  required String flavor,
  required String version,
  required String os,
  required String architecture,
}) =>
    'setup-dart-$channel-$flavor-$version-$os-$architecture-v1';

/// Computes the OS-native path where `@actions/tool-cache` stores a cached SDK.
///
/// `@actions/cache` hashes the exact `paths` strings into its cache version, so
/// the path separators must match what `toolCache.cacheDir` returns on each OS
/// (backslashes on Windows, forward slashes on POSIX).
String expectedToolCachePath({
  required String toolCacheDir,
  required String toolName,
  required String version,
  required String architecture,
  required String os,
}) {
  final ctx = path.Context(
    style: os == 'windows' ? path.Style.windows : path.Style.posix,
  );
  return ctx.join(toolCacheDir, toolName, version, architecture);
}

/// Returns the paths to cache for an installed SDK in `RUNNER_TOOL_CACHE`.
///
/// Includes the `.complete` marker file written by `@actions/tool-cache` so
/// subsequent `toolCache.find()` calls in the same job also hit the local tool
/// cache.
List<String> sdkCachePaths(String sdkPath) => [sdkPath, '$sdkPath.complete'];

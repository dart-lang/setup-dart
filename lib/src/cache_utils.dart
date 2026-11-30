// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:convert';

import 'package:path/path.dart' as path;

/// Parses the `cache` action input (`'true'`, `'false'`, or empty).
///
/// Matches `action.yml`'s default (`true`) when empty.
bool parseCacheInput(String input) {
  return switch (input.trim().toLowerCase()) {
    '' || 'true' => true,
    'false' => false,
    _ => throw FormatException(
        "Unrecognized cache value '$input'. Expected 'true' or 'false'.",
      ),
  };
}

/// Extracts `repository.default_branch` from a GitHub Actions event payload
/// JSON string, returning `null` if unavailable or malformed.
String? extractDefaultBranch(String eventJson) {
  try {
    final decoded = jsonDecode(eventJson);
    if (decoded is Map<String, Object?>) {
      final repo = decoded['repository'];
      if (repo is Map<String, Object?>) {
        final branch = repo['default_branch'];
        if (branch is String && branch.isNotEmpty) {
          return branch;
        }
      }
    }
  } catch (_) {
    // Ignore malformed event payloads and fall back to not saving.
  }
  return null;
}

/// Returns true only when [githubRef] is the repository's [defaultBranch]
/// (`refs/heads/<defaultBranch>`).
///
/// Restricting `saveCache` to the default branch prevents PRs from writing
/// duplicate per-PR SDK caches that can blow past the 10 GB repo cache cap,
/// while still allowing all PRs and feature branches to restore from the
/// default branch's cache.
bool isDefaultBranch({
  required String? githubRef,
  required String? defaultBranch,
}) {
  if (githubRef == null || defaultBranch == null || defaultBranch.isEmpty) {
    return false;
  }
  return githubRef == 'refs/heads/$defaultBranch';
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

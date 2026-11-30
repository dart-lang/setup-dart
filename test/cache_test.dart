// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'package:setup_dart/src/cache_utils.dart';
import 'package:test/test.dart';

void main() {
  group('parseCacheInput', () {
    test('defaults to true when empty', () {
      expect(parseCacheInput(''), isTrue);
      expect(parseCacheInput('   '), isTrue);
    });

    test('parses true and false case-insensitively', () {
      expect(parseCacheInput('true'), isTrue);
      expect(parseCacheInput('TRUE'), isTrue);
      expect(parseCacheInput(' True '), isTrue);
      expect(parseCacheInput('false'), isFalse);
      expect(parseCacheInput('FALSE'), isFalse);
    });

    test('throws FormatException on invalid values', () {
      expect(() => parseCacheInput('yes'), throwsFormatException);
      expect(() => parseCacheInput('1'), throwsFormatException);
    });
  });

  group('extractDefaultBranch', () {
    test('reads repository.default_branch from event JSON', () {
      expect(
        extractDefaultBranch('{"repository": {"default_branch": "main"}}'),
        'main',
      );
      expect(
        extractDefaultBranch('{"repository": {"default_branch": "master"}}'),
        'master',
      );
    });

    test('returns null when missing or malformed', () {
      expect(extractDefaultBranch('{}'), isNull);
      expect(extractDefaultBranch('{"repository": {}}'), isNull);
      expect(
        extractDefaultBranch('{"repository": {"default_branch": ""}}'),
        isNull,
      );
      expect(extractDefaultBranch('not-json'), isNull);
    });
  });

  group('isDefaultBranch', () {
    test('matches refs/heads/<defaultBranch> only', () {
      expect(
        isDefaultBranch(githubRef: 'refs/heads/main', defaultBranch: 'main'),
        isTrue,
      );
      expect(
        isDefaultBranch(
          githubRef: 'refs/heads/master',
          defaultBranch: 'master',
        ),
        isTrue,
      );
    });

    test('returns false for feature branches, PR refs, tags, and nulls', () {
      expect(
        isDefaultBranch(
          githubRef: 'refs/heads/feature',
          defaultBranch: 'main',
        ),
        isFalse,
      );
      expect(
        isDefaultBranch(
          githubRef: 'refs/pull/216/merge',
          defaultBranch: 'main',
        ),
        isFalse,
      );
      expect(
        isDefaultBranch(githubRef: 'refs/tags/v1.8.2', defaultBranch: 'main'),
        isFalse,
      );
      expect(isDefaultBranch(githubRef: null, defaultBranch: 'main'), isFalse);
      expect(
        isDefaultBranch(githubRef: 'refs/heads/main', defaultBranch: null),
        isFalse,
      );
      expect(
        isDefaultBranch(githubRef: 'refs/heads/main', defaultBranch: ''),
        isFalse,
      );
    });
  });

  group('sdkCacheKey', () {
    test('formats resolved SDK key with version suffix', () {
      expect(
        sdkCacheKey(
          channel: 'stable',
          flavor: 'release',
          version: '3.11.0',
          os: 'linux',
          architecture: 'x64',
        ),
        'setup-dart-stable-release-3.11.0-linux-x64-v1',
      );
    });

    test('prevents arm vs arm64 prefix collisions', () {
      final armKey = sdkCacheKey(
        channel: 'stable',
        flavor: 'release',
        version: '3.11.0',
        os: 'linux',
        architecture: 'arm',
      );
      final arm64Key = sdkCacheKey(
        channel: 'stable',
        flavor: 'release',
        version: '3.11.0',
        os: 'linux',
        architecture: 'arm64',
      );
      expect(arm64Key.startsWith(armKey), isFalse);
      expect(armKey.startsWith(arm64Key), isFalse);
    });
  });

  group('expectedToolCachePath', () {
    test('uses POSIX separators on linux and macos', () {
      expect(
        expectedToolCachePath(
          toolCacheDir: '/opt/hostedtoolcache',
          toolName: 'dart',
          version: '3.11.0',
          architecture: 'x64',
          os: 'linux',
        ),
        '/opt/hostedtoolcache/dart/3.11.0/x64',
      );
      expect(
        expectedToolCachePath(
          toolCacheDir: '/Users/runner/hostedtoolcache',
          toolName: 'dart',
          version: '3.15.0-164.0.dev',
          architecture: 'arm64',
          os: 'macos',
        ),
        '/Users/runner/hostedtoolcache/dart/3.15.0-164.0.dev/arm64',
      );
    });

    test('uses Windows separators on windows', () {
      expect(
        expectedToolCachePath(
          toolCacheDir: r'C:\hostedtoolcache\windows',
          toolName: 'dart',
          version: '3.11.0',
          architecture: 'x64',
          os: 'windows',
        ),
        r'C:\hostedtoolcache\windows\dart\3.11.0\x64',
      );
    });
  });

  group('sdkCachePaths', () {
    test('includes sdk directory and tool-cache complete marker', () {
      expect(
        sdkCachePaths('/opt/hostedtoolcache/dart/3.11.0/x64'),
        [
          '/opt/hostedtoolcache/dart/3.11.0/x64',
          '/opt/hostedtoolcache/dart/3.11.0/x64.complete',
        ],
      );
    });
  });
}

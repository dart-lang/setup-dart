// Copyright (c) 2023, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:convert';
import 'dart:js_interop';

import 'package:path/path.dart' as path;
import 'package:pub_semver/pub_semver.dart';

import 'node/actions/core.dart';
import 'node/actions/exec.dart';
import 'node/actions/http_client.dart';
import 'node/actions/tool_cache.dart';
import 'node/fs.dart';
import 'node/os.dart';
import 'node/process.dart';

/// The path of the directory where setup-dart is checked out
@JS('actionRepoRoot')
external String? get actionRepoRoot;

void main(List<String> args) async {
  try {
    await _impl(args);
  } catch (e) {
    _fail('$e');
  }
}

Future<void> _impl(List<String> args) async {
  // sdk
  var sdk = core.getInput('sdk');
  if (sdk.isEmpty) {
    sdk = 'stable';
  }

  // A `3.0` in a workflow file reaches us as a `3` here; to work around that,
  // we promote any int value back to a double.
  if (int.tryParse(sdk) != null && !sdk.contains('.')) {
    // Convert a '3' to a '3.0'.
    sdk = '$sdk.0';
  }

  // flavor
  var flavor = core.getInput('flavor');
  if (flavor.isEmpty) {
    flavor = sdk == 'main' ? 'raw' : 'release';
  } else if (flavor != 'raw' && flavor != 'release') {
    _fail("Unrecognized build flavor '$flavor'.");
    return;
  }
  final raw = flavor == 'raw';

  // os
  final os = getPlatform();

  // architecture
  var architecture = core.getInput('architecture');
  if (architecture.isEmpty) {
    architecture = getArch();
  }

  // calculate version and channel
  String version;
  String channel;

  if (sdk.split('.').length == 2) {
    // Handle the wildcard (`2.19`, `3.1`, ...) format.
    channel = 'stable';

    // Find the latest version for the given sdk release.
    version = await findLatestSdkForRelease(sdk);
  } else if (sdk == 'stable' || sdk == 'beta' || sdk == 'dev') {
    channel = sdk;
    version = raw ? 'latest' : (await latestPublishedVersion(channel, flavor));
  } else if (sdk == 'main') {
    channel = 'main';
    version = 'latest';
  } else {
    version = sdk;

    // Derive the channel from the version string.
    if (sdk.contains('dev')) {
      channel = 'dev';
    } else if (sdk.contains('beta')) {
      channel = 'beta';
    } else if (sdk.contains('main')) {
      _fail('Versions cannot be specified for main channel builds.');
      return;
    } else {
      channel = 'stable';
    }
  }

  core.info('Installing the $os-$architecture Dart SDK version $version from '
      'the $channel ($flavor) channel.');

  // Calculate url based on https://dart.dev/tools/sdk/archive#download-urls.
  final url = 'https://storage.googleapis.com/dart-archive/'
      'channels/$channel/$flavor/$version/sdk/'
      'dartsdk-$os-$architecture-release.zip';

  // Use a cached sdk or download and cache the sdk; using a 'raw' sdk flavor
  // disables caching.
  final toolName = raw ? 'dart_raw' : 'dart';
  var sdkPath = !raw ? toolCache.find(toolName, version, architecture) : '';
  if (sdkPath.isNotEmpty) {
    core.info('Using cached sdk from $sdkPath.');
  } else {
    core.info('$url ...');

    final archivePath = path.join(
      // `RUNNER_TEMP` variable is guaranteed to be present.
      // https://docs.github.com/en/actions/learn-github-actions/variables#default-environment-variables
      process.env('RUNNER_TEMP')!,
      path.url.basename(url),
    );
    await toolCache.downloadTool(url, archivePath).toDart;
    var extractedFolder =
        (await toolCache.extractZip(archivePath).toDart).toDart;
    extractedFolder = path.join(extractedFolder, 'dart-sdk');

    sdkPath = (await toolCache
            .cacheDir(extractedFolder, toolName, version, architecture)
            .toDart)
        .toDart;
  }

  final pubCache = path.join(
      process.env(os == 'windows' ? 'USERPROFILE' : 'HOME')!, '.pub-cache');

  core.exportVariable('DART_HOME', sdkPath);
  core.addPath(path.join(sdkPath, 'bin'));
  core.exportVariable('PUB_CACHE', pubCache);
  core.addPath(path.join(pubCache, 'bin'));

  // Add the directory where 'dart install' places executables.
  final env = <String, String>{};
  for (final key in [
    'DART_DATA_HOME',
    'LOCALAPPDATA',
    'HOME',
    'XDG_STATE_HOME'
  ]) {
    final value = process.env(key);
    if (value != null) {
      env[key] = value;
    }
  }
  final dartInstallBin = path.join(
    _getDartDataHome('install', os, env),
    'bin',
  );
  core.addPath(dartInstallBin);

  // Create the OIDC token used for pub.dev publishing.
  await createPubOIDCToken();

  // Configure the outputs.
  core.setOutput('dart-version', getVersionFromSdk(sdkPath));

  // Register problem matcher.
  final problemMatcher = core.getInput('problem-matcher');
  if (problemMatcher != 'false') {
    // Don't use GITHUB_ACTION_PATH here: the runner only sets it for composite
    // actions, and when setup-dart is a step of a composite action it names
    // the composite action's directory, not ours (#198).
    final actionPath = actionRepoRoot ?? '.';
    print('::add-matcher::${path.join(actionPath, 'dart-analyzer.json')}');
  }

  // Report success; print version.
  await exec.exec('dart', ['--version'.toJS].toJS).toDart;
}

String getVersionFromSdk(String sdkPath) {
  final versionFilePath = path.join(sdkPath, 'version');
  return fs.readFileSync(versionFilePath, 'utf8').trim();
}

/// Returns 'x64', 'ia32', 'arm', or 'arm64'.
String getArch() {
  const supported = ['x64', 'ia32', 'arm', 'arm64'];
  return supported.contains(os.arch) ? os.arch : 'x64';
}

/// Returns 'linux', 'windows', or 'macos'.
String getPlatform() {
  return switch (os.platform) {
    'win32' => 'windows',
    'darwin' => 'macos',
    _ => 'linux'
  };
}

/// This is basically the same as from `package:dart_data_home`, but without
/// using `dart:io` (which is not available in this action).
String _getDartDataHome(
    String packageName, String os, Map<String, String> env) {
  final overridden = env['DART_DATA_HOME'];
  if (overridden != null) {
    return path.join(overridden, packageName);
  }

  String baseDir;
  if (os == 'windows') {
    final localAppData = env['LOCALAPPDATA'] ?? '';
    baseDir = path.join(localAppData, 'Dart');
  } else if (os == 'macos') {
    final home = env['HOME'] ?? '';
    baseDir = path.join(home, 'Library', 'Application Support', 'Dart');
  } else {
    final xdgState = env['XDG_STATE_HOME'] ?? '';
    if (xdgState.isNotEmpty) {
      baseDir = path.join(xdgState, 'Dart');
    } else {
      final home = env['HOME'] ?? '';
      baseDir = path.join(home, '.local', 'state', 'Dart');
    }
  }

  return path.join(baseDir, packageName);
}

// When enabled through env variables, create an OIDC token for publishing on
// pub.dev.
Future<void> createPubOIDCToken() async {
  final tokenRequestUrl = process.env('ACTIONS_ID_TOKEN_REQUEST_URL');
  final tokenRequestToken = process.env('ACTIONS_ID_TOKEN_REQUEST_TOKEN');

  if (tokenRequestUrl == null || tokenRequestToken == null) {
    return;
  }

  final token = (await core.getIDToken('https://pub.dev').toDart).toDart;

  core.exportVariable('PUB_TOKEN', token);

  await exec
      .exec(
          'dart',
          [
            'pub'.toJS,
            'token'.toJS,
            'add'.toJS,
            'https://pub.dev'.toJS,
            '--env-var'.toJS,
            'PUB_TOKEN'.toJS,
          ].toJS)
      .toDart;
}

// https://storage.googleapis.com/dart-archive/channels/stable/release/latest/VERSION
// {
//   "date": "2023-02-07",
//   "version": "2.19.2",
//   "revision": "e46b4f59490230778e907bde2eedb06b062d31be"
// }

// Query google storage for the most recent published SDK version for the given
// channel and flavor.
Future<String> latestPublishedVersion(String channel, String flavor) async {
  final url = 'https://storage.googleapis.com/dart-archive/channels/'
      '$channel/$flavor/latest/VERSION';

  final http = HttpClient(
    'setup-dart',
    <JSAny>[].toJS,
    {
      'allowRedirects': true,
      'maxRedirects': 3,
      'allowRetries': true,
      'maxRetries': 3,
    }.jsify() as JSObject?,
  );

  var response = (await http.get(url).toDart) as HttpClientResponse;
  var data = (await response.readBody().toDart).toDart;
  var json = (jsonDecode(data) as Map).cast<String, Object?>();
  return json['version'] as String;
}

/// Find the latest SDK patch version for the given SDK release.
///
/// [sdkRelease] must be in the form of `major.minor` (e.g., `2.19`).
Future<String> findLatestSdkForRelease(String sdkRelease) async {
  final filePrefix = 'channels/stable/release/$sdkRelease.';
  final url = 'https://storage.googleapis.com/storage/v1/b/dart-archive/o'
      '?prefix=$filePrefix&delimiter=/';

  final http = HttpClient(
    'setup-dart',
    <JSAny>[].toJS,
    {
      'allowRedirects': true,
      'maxRedirects': 3,
      'allowRetries': true,
      'maxRetries': 3,
    }.jsify() as JSObject?,
  );

  // {
  //   "kind": "storage#objects",
  //   "prefixes": [
  //     "channels/stable/release/2.19.0/",
  //     "channels/stable/release/2.19.1/",
  //     ...
  //     "channels/stable/release/2.19.6/"
  //   ]
  // }
  var response = (await http.get(url).toDart) as HttpClientResponse;
  var data = (await response.readBody().toDart).toDart;
  var json = (jsonDecode(data) as Map).cast<String, Object?>();

  final paths = (json['prefixes'] as List).cast<String>();
  final versions = paths.map((p) => (p.split('/')..removeLast()).last).toList();

  // Sort versions by semver and return the highest version.
  final semvers = versions.map(Version.parse).toList();
  semvers.sort();
  return semvers.last.toString();
}

void _fail(String message) {
  // 'core.setFailed' throws when we call it; see #107.
  // core.setFailed(message);

  core.error(message);
  process.exitCode = 1;
}

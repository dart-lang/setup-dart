// Copyright (c) 2026, the Dart project authors.  Please see the AUTHORS file
// for details. All rights reserved. Use of this source code is governed by a
// BSD-style license that can be found in the LICENSE file.

import 'dart:js_interop';

@JS()
external Cache get cache;

@JS()
extension type Cache(JSObject obj) {
  /// Returns true if the GitHub Actions cache service is available.
  external bool isFeatureAvailable();

  /// Restores cache from [primaryKey] (and optional [restoreKeys]) into
  /// [paths]. Returns the matched key, or null on a cache miss.
  ///
  /// With `{lookupOnly: true}` as [options], only checks whether the entry
  /// exists without downloading it.
  external JSPromise<JSString?> restoreCache(
    JSArray<JSString> paths,
    String primaryKey, [
    JSArray<JSString>? restoreKeys,
    JSObject? options,
  ]);

  /// Saves [paths] into the GitHub Actions cache under [key].
  ///
  /// Returns the cache ID, or `-1` if nothing was saved. `@actions/cache` does
  /// not throw when the key is already being saved by another job
  /// (`ReserveCacheError`) or when the upload fails; it logs and returns `-1`.
  external JSPromise<JSNumber> saveCache(
    JSArray<JSString> paths,
    String key,
  );
}

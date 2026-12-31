#!/bin/bash
# Fails if the app could use the internet. private.sh checks the code, private.sh <Blink.app> checks the built app too.
cd "$(dirname "$0")/.."; bad=0; fail() { echo "FAIL $1"; bad=1; }
words='URLSession|URLRequest|URLConnection|NWConnection|NWListener|NWPathMonitor|CFSocket|CFStream|CFHTTP|WKWebView|SFSafariViewController|import (Network|WebKit|CFNetwork|SafariServices|CloudKit|MultipeerConnectivity|GameKit|StoreKit|AdSupport)|NSUbiquitous|ubiquityContainer|https?://|getaddrinfo|socket\('
if grep -nE "$words" ios/Core/*.swift ios/Shared/*.swift ios/Extras/*.swift ios/Sources/*.swift; then fail "networking in the code"; else echo "ok   no networking in the code"; fi
if grep -nE 'isNetworkAccessAllowed *= *true' ios/Sources/*.swift; then fail "Photos is allowed to download"; else echo "ok   Photos is never allowed to download"; fi
[ "$(grep -cE 'isNetworkAccessAllowed *= *false' ios/Sources/Library.swift)" = 3 ] && echo "ok   every request to Photos says so" || fail "a request to Photos doesn't say it must stay offline"
if grep -nE 'packages:|\.package\(|iCloud|aps-environment|com.apple.developer' ios/project.yml; then fail "a package or cloud permission in the project"; else echo "ok   no packages, no cloud permissions"; fi
if [ -n "$1" ]; then
  B="$1/Blink"; [ -f "$1/Blink.debug.dylib" ] && B="$1/Blink.debug.dylib"
  if otool -L "$B" | grep -E 'Network|WebKit|CloudKit|SafariServices|MultipeerConnectivity'; then fail "the built app links networking"; else echo "ok   the built app links no networking"; fi
  if nm -u "$B" | grep -E '_nw_|NSURLSession|NSURLConnection|CFHTTP|CFSocket|NSURLRequest|WKWebView|_getaddrinfo|_connect$'; then fail "the built app calls networking"; else echo "ok   the built app calls no networking"; fi
  [ -d "$1/Frameworks" ] && ls "$1/Frameworks" && fail "somebody else's code is inside the app"
fi
exit $bad

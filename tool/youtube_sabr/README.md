The checked-in `assets/youtube_sabr.js` bundles GoogleVideo 4.1.1 to read audio-only SABR streams in the verified YouTube WebView. It uses the playback context of the selected video and returns bounded binary chunks to Dart. Credentials remain in the WebView and are not forwarded to Googlevideo.

To rebuild after editing `bridge.js`, run from this directory:

```powershell
npm ci --ignore-scripts
node node_modules/esbuild/bin/esbuild bridge.js --bundle --platform=browser --format=iife --target=chrome120 --minify --outfile=../../assets/youtube_sabr.js
```

Then run from the project root:

```powershell
node --test test/youtube_sabr_test.cjs test/youtube_playback_bridge_test.cjs test/youtube_browser_media_test.cjs
```

The bridge disables dependency logging because request URLs and playback context are private. Keep the pinned package lock and bundled license notices when updating dependencies.

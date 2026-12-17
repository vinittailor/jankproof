# JankProof example

A small app with two slow screens, for trying JankProof:

- **The list** wastes about 8 ms building each row, so a fast scroll misses frames on the UI thread.
- **The detail screen** (tap a row) blurs every line, which is slow to draw on the raster thread. It also takes 0.3 to 1.6 seconds to load, so you can see replays wait for loading.

Both have a fast version behind `JankProof.isAfter`.

## Try it

Use a real phone if you have one, because emulator timings are not like a phone's. From this folder:

```
flutter run --profile
```

1. Open the DevTools link it prints and select the **jankproof** tab.
2. Scroll the list on the device. **Live** shows the slow frames; click one to see which function ran.

   ![The Live view with a slow frame selected](../packages/jankproof/screenshots/live.png)
3. In **Prove**, press **Record**, scroll the list and open a row, then press **Stop**.
4. Press **Prove** and keep the app on screen. You get a verdict for each screen after a few minutes.

   ![A Prove result for the example app's list: 96% faster, 10 of 10 pairs](../packages/jankproof/screenshots/prove.png)

On a computer, put the app window beside the browser, not behind it. Windows slows down a covered window, and Prove then refuses to compare because the screen changed speed between runs.

To try the same steps with an AI assistant, see [`jankproof_mcp`](../packages/jankproof_mcp/README.md).

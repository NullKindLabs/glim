# Glim implementation plan

## First release scope

Build for Apple silicon first to validate real monitor control, menu bar behaviour and global shortcuts. Use SwiftUI for the palette, AppKit for window management and Carbon for registered hotkeys. Keep device access in a separate helper process. This avoids a web runtime and an always-on server. Windows and Linux will need separate device and shortcut adapters.

## Interaction design

The sun icon and Control Option Space open a 550-point dark floating panel. Search receives focus on open. The top card groups the target display, refresh action and hardware sliders. Mint marks selection, and distinct glyphs identify four favourite slots. Each row shows the target brightness, edit action and key combination. The footer reports connection state or a shortcut conflict. Editing and applying are separate actions. Defaults leave contrast unchanged.

Use the palette for discovery, then apply saved modes from other apps. No display change should occur during launch, refresh, typing, selection or editing. The learned suggestion always requires a click.

## Backend and data flow

1. Enumerate external NSScreens and map Core Graphics IDs to display UUIDs. Restore the saved display when present, otherwise select the first external screen. Store profiles and learning samples per UUID in UserDefaults.
2. Pass explicit UUIDs and fixed argument arrays to the bundled helper. Read maximum and current values separately. Disable unavailable controls. Normalize valid values to percentages.
3. Serialize requests off the main thread. Commit slider changes on release. Read before writing, skip identical values, wait for the monitor and verify the result. Refresh both readings. Discard stale results after a screen change. Multi-setting writes are independent and cannot guarantee rollback.
4. Record confirmed manual brightness changes in the local weighted average. Keep time buckets separate. Treat stronger personalization as opt-in future work.

## QA and release gates

- Run ./test.sh with Command Line Tools or swift test with XCTest installed. Test profile persistence, time buckets, scaling, UUID routing, unavailable controls and mismatched readback.
- Build with ./build.sh and verify the bundle with codesign --verify --deep --strict .build/Glim.app. With other copies closed, run .build/Glim.app/Contents/MacOS/Glim --smoke-test to print window, shortcut and DDC status and exit.
- On a test display, record original values. Apply each shortcut from another app, verify values through the monitor menu, edit and relaunch, then restore original settings. Verify keyboard search, escape, conflict feedback and contrast opt-out.
- Test unplugging during a write, connecting two identical models, wake from sleep, unsupported HDR controls and an incompatible dock. Confirm no unintended writes and useful recovery messages.
- Before public distribution add signed and notarized packaging, accessibility testing and a hardware compatibility matrix. Review every delegated change and rerun the relevant checks before integration.

## Next milestones

1. Add shortcut rebinding, undo, learning reset, additional favourite slots and status feedback when the palette is hidden. Validate persistence and collisions across relaunch.
2. Add capability-tested volume and input switching with explicit confirmation for disruptive commands. Evaluate per-app profiles and schedules with a visible pause control.
3. Add optional local natural language parsing constrained to known displays, modes and numeric ranges. Preview ambiguous commands. Compare suggestions against the current baseline using opt-in feedback.
4. Evaluate Windows physical monitor APIs and Linux ddcutil with the same simulated transport cases. Treat firmware support as separate vendor-specific work requiring documented update and recovery paths.

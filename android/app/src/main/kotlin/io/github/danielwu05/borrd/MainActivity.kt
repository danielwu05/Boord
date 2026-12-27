package io.github.danielwu05.borrd

import io.flutter.embedding.android.FlutterFragmentActivity

// The biometric prompt needs a FragmentActivity.
class MainActivity : FlutterFragmentActivity() {
    // Back on the start page puts the app in the background, as Android 12 and
    // later do by themselves. Ending it would lose drafts kept in memory.
    override fun finishAfterTransition() {
        if (!isTaskRoot || !moveTaskToBack(true)) super.finishAfterTransition()
    }
}

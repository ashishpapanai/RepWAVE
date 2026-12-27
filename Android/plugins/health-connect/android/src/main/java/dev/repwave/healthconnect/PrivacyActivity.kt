package dev.repwave.healthconnect

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/** Opens Repwave's privacy notes: workouts are only written to Health Connect, nothing is uploaded. */
class PrivacyActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/ashishpapanai/RepWAVE#privacy")))
        finish()
    }
}

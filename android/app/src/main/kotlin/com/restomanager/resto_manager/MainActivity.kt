package com.restomanager.resto_manager

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import java.lang.ref.WeakReference

/**
 * Écran de l'application. Le moteur Flutter est fourni par [MoteurFlutter] et
 * n'est pas détruit avec l'écran : fermer l'application depuis les récentes
 * ne coupe ni la connexion temps réel ni la veille des commandes.
 */
class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine = MoteurFlutter.obtenir(context)

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        activite = WeakReference(this)
        appliquerIntention(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        appliquerIntention(intent)
    }

    override fun onDestroy() {
        if (activite?.get() === this) activite = null
        super.onDestroy()
    }

    /** Ouvert par une alerte : affichage par-dessus l'écran verrouillé. */
    private fun appliquerIntention(intent: Intent?) {
        if (intent?.getBooleanExtra(EXTRA_ALERTE, false) == true) afficherSurVerrouillage(true)
    }

    /** Affichage sur l'écran verrouillé + allumage, le temps de l'écran bloquant. */
    fun afficherSurVerrouillage(actif: Boolean) {
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(actif)
            setTurnScreenOn(actif)
        } else {
            @Suppress("DEPRECATION")
            val drapeaux = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
            if (actif) window.addFlags(drapeaux) else window.clearFlags(drapeaux)
        }
        if (actif) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
    }

    fun ouvrirReglage(reglage: String) {
        if (reglage == "notifications" && Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED &&
            !notificationsDemandees
        ) {
            // Première demande : fenêtre système standard.
            notificationsDemandees = true
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1)
            return
        }
        intentionReglage(this, reglage)?.let { startActivity(it) }
    }

    private var notificationsDemandees = false

    companion object {
        private const val EXTRA_ALERTE = "alerte"
        private var activite: WeakReference<MainActivity>? = null

        /** Écran actuellement ouvert, s'il existe. */
        val courante: MainActivity? get() = activite?.get()

        fun intentionAlerte(ctx: Context): Intent =
            Intent(ctx, MainActivity::class.java)
                .putExtra(EXTRA_ALERTE, true)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)

        fun intentionReglage(ctx: Context, reglage: String): Intent? {
            val paquet = Uri.parse("package:${ctx.packageName}")
            return when (reglage) {
                "superposition" -> if (Build.VERSION.SDK_INT >= 23) Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, paquet) else null
                "pleinEcran" -> if (Build.VERSION.SDK_INT >= 34) Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, paquet) else null
                "batterie" -> if (Build.VERSION.SDK_INT >= 23) {
                    @Suppress("BatteryLife")
                    Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, paquet)
                } else null
                "notifications" -> if (Build.VERSION.SDK_INT >= 26) {
                    Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, ctx.packageName)
                } else null
                else -> null
            }
        }
    }
}

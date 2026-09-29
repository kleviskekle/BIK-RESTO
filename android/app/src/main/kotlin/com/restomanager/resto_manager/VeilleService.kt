package com.restomanager.resto_manager

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * Service au premier plan : garde le processus (et donc la connexion temps
 * réel Supabase côté Dart, dans [MoteurFlutter]) actif quand l'application
 * est en arrière-plan, l'écran éteint, ou l'application fermée depuis les
 * applications récentes (stopWithTask="false"). Arrêté à la déconnexion.
 */
class VeilleService : Service() {
    private var verrouCpu: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = AlerteNative.notificationVeille(this)
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(AlerteNative.ID_VEILLE, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(AlerteNative.ID_VEILLE, notification)
        }
        if (verrouCpu == null) {
            // Processeur actif écran éteint : les événements temps réel arrivent sans délai.
            verrouCpu = getSystemService(PowerManager::class.java)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "resto_manager:veille")
                .apply { acquire() }
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        verrouCpu?.let { if (it.isHeld) it.release() }
        verrouCpu = null
        super.onDestroy()
    }

    companion object {
        fun demarrer(ctx: Context) {
            val intent = Intent(ctx, VeilleService::class.java)
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(intent) else ctx.startService(intent)
        }

        fun arreter(ctx: Context) {
            ctx.stopService(Intent(ctx, VeilleService::class.java))
        }
    }
}

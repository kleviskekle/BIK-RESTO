package com.restomanager.resto_manager

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings

/**
 * Notifications système des écrans bloquants :
 *  - « nouvelle commande » (postes de préparation) : cloche de cuisine ;
 *  - « commande prête » (vendeurs) : carillon doux.
 * Notification plein écran (full-screen intent) + son en boucle (FLAG_INSISTENT)
 * tant qu'elle n'est pas retirée.
 */
object AlerteNative {
    const val ID_ALERTE = 4201
    const val ID_VEILLE = 4202

    private const val CANAL_CUISINE = "alerte_nouvelle_commande"
    private const val CANAL_PRETE = "alerte_commande_prete"
    const val CANAL_VEILLE = "veille_commandes"

    private val VIBRATION = longArrayOf(0, 500, 200, 500, 200, 300, 1000)

    /** État des autorisations utiles aux alertes. */
    fun permissions(ctx: Context): Map<String, Boolean> {
        val nm = ctx.getSystemService(NotificationManager::class.java)
        val pm = ctx.getSystemService(PowerManager::class.java)
        return mapOf(
            "superposition" to (Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(ctx)),
            "pleinEcran" to (Build.VERSION.SDK_INT < 34 || nm.canUseFullScreenIntent()),
            "notifications" to (
                if (Build.VERSION.SDK_INT >= 33)
                    ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
                else nm.areNotificationsEnabled()
                ),
            "batterie" to (Build.VERSION.SDK_INT < 23 || pm.isIgnoringBatteryOptimizations(ctx.packageName)),
        )
    }

    fun creerCanaux(ctx: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = ctx.getSystemService(NotificationManager::class.java)
        val attributs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        fun canalAlerte(id: String, nom: String, son: String) = NotificationChannel(id, nom, NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Écran bloquant : sonne jusqu'à l'action requise"
            setSound(sonUri(ctx, son), attributs)
            enableVibration(true)
            vibrationPattern = VIBRATION
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            setBypassDnd(true)
        }
        nm.createNotificationChannel(canalAlerte(CANAL_CUISINE, "Nouvelles commandes (préparation)", "cloche_cuisine"))
        nm.createNotificationChannel(canalAlerte(CANAL_PRETE, "Commandes prêtes (service)", "carillon_pret"))
        nm.createNotificationChannel(
            NotificationChannel(CANAL_VEILLE, "Réception des commandes", NotificationManager.IMPORTANCE_LOW).apply {
                description = "Maintient la réception des commandes quand l'application est en arrière-plan"
                setShowBadge(false)
            },
        )
    }

    private fun sonUri(ctx: Context, nom: String): Uri =
        Uri.parse("android.resource://${ctx.packageName}/raw/$nom")

    fun ouvrirApplication(ctx: Context): PendingIntent {
        val intent = Intent(ctx, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
        return PendingIntent.getActivity(
            ctx, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun constructeur(ctx: Context, canal: String): Notification.Builder =
        if (Build.VERSION.SDK_INT >= 26) Notification.Builder(ctx, canal)
        else @Suppress("DEPRECATION") Notification.Builder(ctx)

    /** Notification plein écran, son et vibration en boucle jusqu'à [retirer]. */
    fun notifier(ctx: Context, son: String, titre: String, texte: String) {
        creerCanaux(ctx)
        val cuisine = son == "cloche_cuisine"
        // Rouvre l'écran (même fermé depuis les récentes) par-dessus l'écran verrouillé.
        val ouvrir = PendingIntent.getActivity(
            ctx, 1, MainActivity.intentionAlerte(ctx), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val b = constructeur(ctx, if (cuisine) CANAL_CUISINE else CANAL_PRETE)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(titre)
            .setContentText(texte)
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(ouvrir)
            .setFullScreenIntent(ouvrir, true)
            .setOngoing(true)
            .setAutoCancel(true)
        if (Build.VERSION.SDK_INT < 26) {
            @Suppress("DEPRECATION")
            b.setPriority(Notification.PRIORITY_MAX)
                .setSound(sonUri(ctx, son))
                .setVibrate(VIBRATION)
        }
        val notification = b.build()
        notification.flags = notification.flags or Notification.FLAG_INSISTENT
        ctx.getSystemService(NotificationManager::class.java).notify(ID_ALERTE, notification)
    }

    fun retirer(ctx: Context) {
        ctx.getSystemService(NotificationManager::class.java).cancel(ID_ALERTE)
    }

    /** Notification discrète du service de veille (obligatoire pour un service au premier plan). */
    fun notificationVeille(ctx: Context): Notification {
        creerCanaux(ctx)
        return constructeur(ctx, CANAL_VEILLE)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("BIK Resto en service")
            .setContentText("Réception des commandes active")
            .setContentIntent(ouvrirApplication(ctx))
            .setOngoing(true)
            .build()
    }

    /** Allume l'écran quelques secondes (l'activité prend ensuite le relais). */
    @Suppress("DEPRECATION")
    fun reveillerEcran(ctx: Context) {
        val pm = ctx.getSystemService(PowerManager::class.java)
        if (pm.isInteractive) return
        pm.newWakeLock(
            PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP or PowerManager.ON_AFTER_RELEASE,
            "resto_manager:alerte",
        ).acquire(10_000)
    }
}

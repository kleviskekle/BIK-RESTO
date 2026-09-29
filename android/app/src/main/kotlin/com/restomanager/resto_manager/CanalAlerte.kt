package com.restomanager.resto_manager

import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Canal « resto_manager/alerte_systeme » entre Dart et Android. Branché une
 * seule fois sur le moteur (qui vit plus longtemps que l'écran) : les actions
 * qui touchent la fenêtre passent par l'écran courant s'il existe.
 */
object CanalAlerte {
    private const val NOM = "resto_manager/alerte_systeme"

    fun brancher(app: Context, moteur: FlutterEngine) {
        AlerteNative.creerCanaux(app)
        MethodChannel(moteur.dartExecutor.binaryMessenger, NOM).setMethodCallHandler { appel, resultat ->
            try {
                when (appel.method) {
                    "permissions" -> resultat.success(AlerteNative.permissions(app))
                    "ouvrirReglage" -> {
                        val reglage = appel.argument<String>("reglage") ?: ""
                        val ecran = MainActivity.courante
                        if (ecran != null) ecran.ouvrirReglage(reglage) else ouvrirReglageSansEcran(app, reglage)
                        resultat.success(null)
                    }
                    "demarrerVeille" -> {
                        VeilleService.demarrer(app)
                        resultat.success(null)
                    }
                    "arreterVeille" -> {
                        VeilleService.arreter(app)
                        resultat.success(null)
                    }
                    "alerter" -> {
                        alerter(
                            app,
                            appel.argument<String>("son") ?: "cloche_cuisine",
                            appel.argument<String>("titre") ?: "BIK Resto",
                            appel.argument<String>("texte") ?: "",
                        )
                        resultat.success(null)
                    }
                    "retirerNotification" -> {
                        AlerteNative.retirer(app)
                        resultat.success(null)
                    }
                    "finAlerte" -> {
                        AlerteNative.retirer(app)
                        MainActivity.courante?.afficherSurVerrouillage(false)
                        resultat.success(null)
                    }
                    else -> resultat.notImplemented()
                }
            } catch (e: Exception) {
                resultat.error("ALERTE_SYSTEME", e.message, null)
            }
        }
    }

    /**
     * Commande à traiter alors que l'écran n'est pas affiché (arrière-plan,
     * autre application, écran verrouillé, ou application fermée depuis les
     * récentes) : écran allumé, notification plein écran qui sonne en boucle,
     * et réouverture de l'écran par-dessus tout si la superposition est accordée.
     */
    private fun alerter(app: Context, son: String, titre: String, texte: String) {
        MainActivity.courante?.afficherSurVerrouillage(true)
        AlerteNative.reveillerEcran(app)
        AlerteNative.notifier(app, son, titre, texte)
        if (Build.VERSION.SDK_INT < 23 || Settings.canDrawOverlays(app)) {
            app.startActivity(MainActivity.intentionAlerte(app))
        }
    }

    private fun ouvrirReglageSansEcran(app: Context, reglage: String) {
        val intent = MainActivity.intentionReglage(app, reglage) ?: return
        app.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }
}

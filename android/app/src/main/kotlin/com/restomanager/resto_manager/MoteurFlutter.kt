package com.restomanager.resto_manager

import android.content.Context
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * Moteur Flutter unique, indépendant de l'écran : il survit à la fermeture de
 * l'application depuis les applications récentes (tant que [VeilleService]
 * tourne). La connexion temps réel et la veille des commandes (côté Dart)
 * continuent donc, et l'écran est rouvert quand une commande arrive.
 */
object MoteurFlutter {
    private const val ID = "moteur_principal"

    fun obtenir(ctx: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ID)?.let { return it }
        val app = ctx.applicationContext
        // Les plugins (Supabase, audio, vibration...) sont enregistrés automatiquement.
        val moteur = FlutterEngine(app)
        CanalAlerte.brancher(app, moteur)
        moteur.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        FlutterEngineCache.getInstance().put(ID, moteur)
        return moteur
    }
}

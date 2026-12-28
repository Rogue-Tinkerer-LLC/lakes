package com.roguetinkerer.sonar

import android.content.Context
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

class MainActivity : FlutterActivity() {
    private var gps: GpsStream? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val manager = applicationContext.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        val stream = GpsStream(manager)
        gps = stream
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.roguetinkerer.sonar/gps")
            .setStreamHandler(stream)
    }

    // Android 9 and older keep feeding a listener in the background, and the app uses location only
    // while it is open. Dart is not told, so its stream carries on when the app returns.
    override fun onStart() {
        super.onStart()
        gps?.resume()
    }

    override fun onStop() {
        gps?.pause()
        super.onStop()
    }

    // Tearing down the engine does not cancel the stream, so the GPS would stay on.
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        gps?.onCancel(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }
}

/** Streams GPS fixes. Location.getAltitude is always the height above the WGS84 ellipsoid. */
private class GpsStream(private val manager: LocationManager) :
    EventChannel.StreamHandler, LocationListener {
    private var events: EventChannel.EventSink? = null
    private var shown = false

    // Dart can start listening after the app has left the screen, so this waits for resume.
    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        events = sink
        if (shown) request()
    }

    fun resume() {
        shown = true
        if (events != null) request()
    }

    fun pause() {
        shown = false
        manager.removeUpdates(this)
    }

    private fun request() {
        try {
            manager.requestLocationUpdates(LocationManager.GPS_PROVIDER, INTERVAL_MS, 0f, this)
        } catch (e: SecurityException) {
            events?.error("denied", e.message, null)
        } catch (e: IllegalArgumentException) {
            events?.error("no_gps", e.message, null)
        }
    }

    override fun onCancel(arguments: Any?) {
        manager.removeUpdates(this)
        events = null
    }

    override fun onLocationChanged(location: Location) {
        events?.success(
            mapOf(
                "time" to location.time,
                "lat" to location.latitude,
                "lon" to location.longitude,
                "accuracy" to if (location.hasAccuracy()) location.accuracy.toDouble() else null,
                "height" to if (location.hasAltitude()) location.altitude else null,
                "height_accuracy" to heightAccuracy(location),
                "speed" to if (location.hasSpeed()) location.speed.toDouble() else null,
                "course" to if (location.hasBearing()) location.bearing.toDouble() else null,
            )
        )
    }

    override fun onProviderDisabled(provider: String) {
        events?.error("off", null, null)
    }

    // Android 10 and older call these two and crash when they are missing.
    override fun onProviderEnabled(provider: String) {}

    @Deprecated("Never called on Android 10 and newer")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

    private fun heightAccuracy(location: Location): Double? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && location.hasVerticalAccuracy()) {
            location.verticalAccuracyMeters.toDouble()
        } else {
            null
        }

    private companion object {
        const val INTERVAL_MS = 1000L
    }
}

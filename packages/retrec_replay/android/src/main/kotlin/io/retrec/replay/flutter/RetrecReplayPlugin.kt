package io.retrec.replay.flutter

import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware

/** Flutter's entry point for the plugin; the implementation ships obfuscated in the Retrec Android SDK module `io.retrec.replay.internal:flutter`. **/
public class RetrecReplayPlugin private constructor(plugin: RetrecFlutterPlugin) : FlutterPlugin by plugin, ActivityAware by plugin {
    public constructor() : this(RetrecFlutterPlugin())
}

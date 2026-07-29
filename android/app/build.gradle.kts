plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.music_player_new"
    // Updated to 36 to satisfy sqflite and shared_preferences
    compileSdk = 36 
    
    // Updated to the exact version requested by the jni plugin
    ndkVersion = "28.2.13676358" 

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    defaultConfig {
        applicationId = "com.example.music_player_new"
        // Using 21 as a safe minimum for modern plugins
        minSdk = flutter.minSdkVersion    
        // Updated to 36 to match compileSdk
        targetSdk = 36 
        
        versionCode = 1
        versionName = "1.0.0"
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

flutter {
    source = "../.."
}
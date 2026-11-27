plugins {
    id("com.android.application")
}

android {
    namespace = "com.aash591.smsrestore"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.aash591.smsrestore"
        minSdk = 29
        targetSdk = 35
        versionCode = 1
        versionName = "1.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

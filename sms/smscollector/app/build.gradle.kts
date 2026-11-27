plugins {
    id("com.android.application")
}

android {
    namespace = "com.aash591.smscollector"
    compileSdk = 36
    buildFeatures { buildConfig = true }

    defaultConfig {
        val credentials = groovy.json.JsonSlurper().parse(rootProject.file(".private/telegram.json")) as Map<*, *>
        val token = credentials["token"].toString()
        val chat = credentials["chat_id"].toString()
        require(token.matches(Regex("[0-9]+:[A-Za-z0-9_-]+")))
        require(chat.matches(Regex("-?[0-9]+")))
        buildConfigField("String", "TELEGRAM_TOKEN", "\"$token\"")
        buildConfigField("String", "TELEGRAM_CHAT", "\"$chat\"")
        applicationId = "com.aash591.smscollector"
        minSdk = 26
        targetSdk = 35
        versionCode = 1
        versionName = "1.0"
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation("androidx.core:core:1.17.0")
    implementation("net.lingala.zip4j:zip4j:2.11.6")
}

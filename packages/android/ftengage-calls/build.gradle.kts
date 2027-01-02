apply(plugin = "com.android.library")
apply(plugin = "org.jetbrains.kotlin.android")
apply(plugin = "maven-publish")

configure<com.android.build.gradle.LibraryExtension> {
    namespace = "io.ftengage.calls"
    compileSdk = 36
    defaultConfig {
        minSdk = 23
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    publishing {
        singleVariant("release") {
            withSourcesJar()
        }
    }
}

afterEvaluate {
    configure<PublishingExtension> {
        publications {
            create<MavenPublication>("release") {
                from(components["release"])
                groupId = "com.github.devfunmilayor"
                artifactId = "ft-engage-android-calls"
                version = (findProperty("ftEngageVersion") as String?) ?: "0.45.1"
            }
        }
    }
}

configure<org.jetbrains.kotlin.gradle.dsl.KotlinAndroidProjectExtension> {
    compilerOptions {
        jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)
    }
}

dependencies {
    "api"(project(":ftengage"))
    "compileOnly"(project(":ftengage-chat"))
    "api"("io.github.webrtc-sdk:android:150.7871.09")
    "implementation"("com.squareup.okhttp3:okhttp:4.12.0")
}

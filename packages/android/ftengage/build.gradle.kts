apply(plugin = "com.android.library")
apply(plugin = "org.jetbrains.kotlin.android")
apply(plugin = "maven-publish")

configure<com.android.build.gradle.LibraryExtension> {
    namespace = "io.ftengage"
    compileSdk = 36
    defaultConfig {
        minSdk = 23
        consumerProguardFiles("consumer-rules.pro")
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    testOptions {
        unitTests.isReturnDefaultValues = true
        unitTests.isIncludeAndroidResources = true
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
                artifactId = "ft-engage-android"
                version = (findProperty("ftEngageVersion") as String?) ?: "0.23.0"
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
    "compileOnly"("com.google.mlkit:genai-prompt:1.0.0-beta5")
    "compileOnly"("com.google.android.play:integrity:1.6.0")
    "compileOnly"("com.android.installreferrer:installreferrer:2.2")
    "compileOnly"("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.10.2")
    "compileOnly"("com.squareup.okhttp3:okhttp:4.12.0")
    "testImplementation"("junit:junit:4.13.2")
    "testImplementation"("com.squareup.okhttp3:okhttp:4.12.0")
    "testImplementation"("org.json:json:20180813")
    "testImplementation"("org.robolectric:robolectric:4.16")
}

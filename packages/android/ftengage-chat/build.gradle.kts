apply(plugin = "com.android.library")
apply(plugin = "org.jetbrains.kotlin.android")
apply(plugin = "org.jetbrains.kotlin.plugin.compose")
apply(plugin = "maven-publish")

configure<com.android.build.gradle.LibraryExtension> {
    namespace = "io.ftengage.chat"
    compileSdk = 36
    defaultConfig {
        minSdk = 23
    }
    buildFeatures {
        compose = true
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    testOptions {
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
                artifactId = "ft-engage-android-chat"
                version = (findProperty("ftEngageVersion") as String?) ?: "0.28.0"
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
    val bom = platform("androidx.compose:compose-bom:2025.12.01")
    "api"(project(":ftengage"))
    "api"("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.10.2")
    "implementation"("com.squareup.okhttp3:okhttp:4.12.0")
    "implementation"(bom)
    "implementation"("androidx.compose.ui:ui")
    "implementation"("androidx.compose.foundation:foundation")
    "implementation"("androidx.compose.material3:material3")
    "implementation"("androidx.compose.material:material-icons-extended")
    "implementation"("androidx.activity:activity-compose:1.10.1")
    "testImplementation"("junit:junit:4.13.2")
    "testImplementation"("org.json:json:20180813")
    "testImplementation"("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.10.2")
    "testImplementation"("org.robolectric:robolectric:4.16")
    "testImplementation"(bom)
    "testImplementation"("androidx.compose.ui:ui-test-junit4")
    "debugImplementation"("androidx.compose.ui:ui-test-manifest")
}
